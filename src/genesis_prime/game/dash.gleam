//// The player's dash: the client's 0x00DE (the double-tap press) or 0x015C (the dash out of a
//// knockdown) names a direction, and the server pays the dash's cost from the dash energy. A feature of the game connection's rule
//// (genesis_prime/game/connection) taken from inside 0x038C with the player in the world.
////
//// ```
//// load: GameFormula 419 to 422 and 477 to 480 ─▶ Spell4 of each direction ─▶ its innate costs ─▶ Dashes
//// 0x00DE or 0x015C {direction} ─▶ take(dashes, kind, life, resources, body)
////      alive, the cost held                ─▶ Pays(payments): the connection pays them (class_resource.pay),
////                                             0x935 of stat 9 to the player, nothing to viewers
////      dead, or the energy below the cost  ─▶ Dropped(reason): a log line, the true value sent again
////      a direction the client never sends  ─▶ a refusal that ends the connection
////      a body the client's reader refuses  ─▶ a refusal that ends the connection
//// ```
////
//// - **The dash is the client's own movement.** It sets a local dash state and sends only
////   0x00DE or 0x015C; no cast is created, so the server answers with no cast and no 0x7ff. Its
////   movement reaches the server in 0x637 and viewers through the movement relay
////   (`dash.client_movement`).
//// - **One rule, two messages** (`opcode.0xde`, `opcode.0x15c`): the same cost, the same
////   meter, the same 0x935; only the spells differ.
//// - **The direction** 1 to 4 of 0x00DE names GameFormula 421, 422, 419 and 420, whose dataint0
////   is the Spell4 on foot: Forward 25295, Backward 25296, Left 25293 and Right 25294
////   (`0x14039ef50`). That of 0x015C names GameFormula 479, 480, 477 and 478: Forward 28772,
////   Backward 28773, Left 28770 and Right 28771 (`opcode.0x15c`, `0x14039f590`). The spell's cost is its innate cost, 100 of type 16, which
////   reads resource slot 7, the dash energy (genesis_prime/shared/spell_plan).
//// - **A dash the server cannot pay** is dropped: the client's own press check refuses a dash
////   below 100 or from a dead player before it sends, so only a client holding a stale energy
////   or a stale death state sends one. The connection writes a log line and the true energy
////   again so the client corrects its meter (the server's choice).
//// - **The effect of a dash spell and the passives that trigger on a dash** are not handled:
////   the effect of the knockdown dash spells (type 27, CC state 8) and of the press spells
////   (type 2) has no reader in the client, and no event of the cast rule fires a dash's
////   procs (`gaps`).

import genesis_prime/client_connection.{type Undecoded, type Unwritten}
import genesis_prime/game/cast/cost
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/player_life
import genesis_prime/gap
import genesis_prime/message/dash
import genesis_prime/message/dash_press
import genesis_prime/shared/class_resource.{type Payment, type Resources}
import genesis_prime/shared/spell_plan.{type Cost}
import genesis_prime/table/game_formula
import genesis_prime/table/id.{GameFormulaId, Spell4Id}
import genesis_prime/table/loader/store as table_store
import genesis_prime/table/spell4
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result

/// The dash of each direction: its Spell4 and what the press pays.
pub opaque type Dashes {
  Dashes(by_direction: Dict(#(Kind, Int), Dash))
}

/// Which message the client sent a dash in: both are paid by the same rule.
pub type Kind {
  /// 0x00DE, the ordinary dash press.
  Press
  /// 0x015C, the dash out of a knockdown.
  Knockdown
}

type Dash {
  Dash(spell4_id: Int, costs: List(Cost))
}

const dashes_key: table_store.DerivedKey(Dashes) =
  table_store.DerivedKey("Dashes")

/// Each message, each direction the client sends in it and the GameFormula row that names
/// its dash spell: for 0x015C 1 Forward 479, 2 Backward 480, 3 Left 477, 4 Right 478
/// (`0x14039f590`); for 0x00DE 1 Forward 421, 2 Backward 422, 3 Left 419, 4 Right 420
/// (`0x14039ef50`, dataint0 the spell on foot).
const direction_formulas = [
  #(Press, 1, 421),
  #(Press, 2, 422),
  #(Press, 3, 419),
  #(Press, 4, 420),
  #(Knockdown, 1, 479),
  #(Knockdown, 2, 480),
  #(Knockdown, 3, 477),
  #(Knockdown, 4, 478),
]

/// What a 0x015C the client may send asks for.
pub type Taken {
  /// Pay these from the dash energy.
  Pays(payments: List(Payment))
  /// A dash the client's own checks would have refused: dropped.
  Dropped(reason: Dropped)
}

/// Why a dash is dropped, for the log line.
pub type Dropped {
  /// The player is dead.
  PlayerDead
  /// The energy held is below the cost: the result the client's check gives.
  EnergyBelowCost(result: Int)
  /// The cost is one the server holds no energy for, with the result its check gives.
  CostNotHeld(result: Int)
}

/// Why a 0x015C is refused: the client's own code never sends it. The connection ends.
pub type Refusal {
  /// A body the client's own reader would refuse.
  NotDecoded(undecoded: Undecoded)
  /// A direction the client never writes.
  UnknownDirection(unwritten: Unwritten)
}

/// Why the dashes cannot be built from the tables.
type BuildError {
  /// A GameFormula row of a direction is missing.
  NoFormula(id: Int)
  /// The Spell4 a GameFormula row names is missing.
  NoSpell(formula_id: Int, spell4_id: Int)
  /// The spell's costs cannot be read.
  CostNotPlanned(spell4_id: Int, error: spell_plan.PlanError)
}

/// The dashes as a value the tables' load builds once, under the tables' key
/// (genesis_prime/table/loader/store `derived`). A missing GameFormula or Spell4 row
/// fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: dashes_key, build: fn(tables) {
    build(tables:) |> result.map_error(describe_build)
  })
}

/// The dashes the tables' load built.
pub fn dashes(tables tables: table_store.Tables) -> Dashes {
  table_store.derived(tables:, key: dashes_key)
}

fn build(tables tables: table_store.Tables) -> Result(Dashes, BuildError) {
  list.try_map(direction_formulas, fn(entry) {
    let #(kind, direction, formula_id) = entry
    use formula <- result.try(
      game_formula.get(tables:, id: GameFormulaId(formula_id))
      |> result.replace_error(NoFormula(id: formula_id)),
    )
    let spell4_id = formula.dataint0
    use row <- result.try(
      spell4.get(tables:, id: Spell4Id(spell4_id))
      |> result.replace_error(NoSpell(formula_id:, spell4_id:)),
    )
    use costs <- result.map(
      spell_plan.innate_costs(row:)
      |> result.map_error(CostNotPlanned(spell4_id:, error: _)),
    )
    #(#(kind, direction), Dash(spell4_id:, costs:))
  })
  |> result.map(fn(entries) { Dashes(by_direction: dict.from_list(entries)) })
}

fn describe_build(error error: BuildError) -> String {
  case error {
    NoFormula(id:) ->
      "the table GameFormula has no row "
      <> int.to_string(id)
      <> ", which names a dash spell"
    NoSpell(formula_id:, spell4_id:) ->
      "the table Spell4 has no row "
      <> int.to_string(spell4_id)
      <> ", the dash spell GameFormula "
      <> int.to_string(formula_id)
      <> " names"
    CostNotPlanned(spell4_id:, error:) ->
      "the cost of the dash spell "
      <> int.to_string(spell4_id)
      <> " cannot be read: "
      <> spell_plan.describe(error:)
  }
}

/// The Spell4 the dash of a direction is, `Error(Nil)` for a direction the client never sends.
pub fn spell4_id_of(
  dashes dashes: Dashes,
  kind kind: Kind,
  direction direction: Int,
) -> Result(Int, Nil) {
  dict.get(dashes.by_direction, #(kind, direction))
  |> result.map(fn(dash) { dash.spell4_id })
}

/// The innate costs of the dash of a direction, `Error(Nil)` for a direction the client never
/// sends.
pub fn costs_of(
  dashes dashes: Dashes,
  kind kind: Kind,
  direction direction: Int,
) -> Result(List(Cost), Nil) {
  dict.get(dashes.by_direction, #(kind, direction))
  |> result.map(fn(dash) { dash.costs })
}

/// What the client's 0x015C or 0x00DE asks for: the payment of the dash's cost, or why it is
/// dropped or refused.
pub fn take(
  dashes dashes: Dashes,
  kind kind: Kind,
  life life: player_life.State,
  resources resources: Resources,
  body body: BitArray,
) -> Result(Taken, Refusal) {
  use direction <- result.try(
    direction_of(kind:, body:) |> result.map_error(NotDecoded),
  )
  use costs <- result.try(
    costs_of(dashes:, kind:, direction:)
    |> result.replace_error(
      UnknownDirection(client_connection.Unwritten(
        message_id: message_id_of(kind:),
        field: "the direction",
        value: direction,
      )),
    ),
  )
  case life {
    player_life.Dead -> Ok(Dropped(reason: PlayerDead))
    player_life.Alive ->
      case cost.costs_paid(costs:, resources:) {
        Ok(paid) -> Ok(Pays(payments: paid.payments))
        Error(cast_state.Unpaid(result:)) ->
          Ok(Dropped(reason: EnergyBelowCost(result:)))
        Error(cast_state.Unheld(result:))
        | Error(cast_state.UnreadSpend(result:, ..)) ->
          Ok(Dropped(reason: CostNotHeld(result:)))
      }
  }
}

fn message_id_of(kind kind: Kind) -> Int {
  case kind {
    Press -> dash_press.message_id
    Knockdown -> dash.message_id
  }
}

/// The direction in the body of the message of this kind.
fn direction_of(
  kind kind: Kind,
  body body: BitArray,
) -> Result(Int, Undecoded) {
  case kind {
    Press ->
      dash_press.decode(body)
      |> client_connection.decoded(message_id: dash_press.message_id)
      |> result.map(fn(asked) { asked.direction })
    Knockdown ->
      dash.decode(body)
      |> client_connection.decoded(message_id: dash.message_id)
      |> result.map(fn(asked) { asked.direction })
  }
}

/// A sentence that says why a dash is dropped, for the log.
pub fn describe_dropped(kind kind: Kind, reason reason: Dropped) -> String {
  let name = case kind {
    Press -> "0x00DE"
    Knockdown -> "0x015C"
  }
  case reason {
    PlayerDead ->
      name
      <> " from a dead player is dropped: the client's own check refuses a dash then"
    EnergyBelowCost(result:) ->
      name
      <> " with the dash energy below its cost (result "
      <> int.to_string(result)
      <> ") is dropped: the client's own check refuses a dash then, so its energy is stale"
    CostNotHeld(result:) ->
      name
      <> " is dropped: its cost is one the server holds no energy for (result "
      <> int.to_string(result)
      <> ")"
  }
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotDecoded(undecoded:) -> client_connection.describe_undecoded(undecoded:)
    UnknownDirection(unwritten:) ->
      client_connection.describe_unwritten(unwritten:)
  }
}

/// What the dash leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Dash",
      missing: "the effect of a dash out of a knockdown (its spells' effect is of a type the client has no reader for) is not carried out, though its cost is paid, and the passive abilities that trigger on a dash are not handled: the server has no knockdown of a player and no event of the cast rule fires a dash's procs",
    ),
    gap.Entry(
      area: "Dash",
      missing: "the effect of each press spell (Spell4Effects type 2, which the client's effect switch has no case for) is not carried out and nothing is sent for it: the client cannot say what a cast would do, and a retail recording of a dash would show whether an effect message follows the press",
    ),
    gap.Entry(
      area: "Dash",
      missing: "the refusals the client makes before it sends 0x00DE are not made again: a dash under way (500 ms, GameFormula 268 dataint01) or a jump request pending, which the server cannot tell from a press as it holds no window, and a unit off the ground, in a spaceship going forward or backward, or held in a crowd-control state of flag 2, for which the server holds no applied movement flags and no crowd-control state of a player; a false refusal ends the connection, so a paid press is taken at any time",
    ),
    gap.Entry(
      area: "Dash",
      missing: "the 500 ms window after a dash in which the client allows no second dash, and the global cooldown a dash press starts, are not kept: the server takes a paid dash at any time and starts no cooldown (GameFormula 482 and 483, SpellCoolDown 114)",
    ),
  ]
}
