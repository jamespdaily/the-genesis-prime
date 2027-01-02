//// The things that move a player for stepping on them, by the unit's own rule. A pad at a
//// hidden cave of an open-world event places the player at the cave's other end: the client
//// offers no use of Creature2 37865 (no activate spell, no portal), so the server moves
//// them. A teleporter pad of the client's map, keyed by its WorldLocation2 marker, takes the
//// player to another marker, of its own world or of another. A Jumpshroom or a dust devil,
//// which has no activate spell either, throws the player by its spell.
////
//// ```
//// content.load: rows ─▶ select(rows, tables) ─▶ Pads | refusals (the load stops)
//// a move from off a pad to on it ─▶ walked (genesis_prime/unit/take carries it out)
////   ├ WithinTheMap ─▶ the current cast stopped, then projector_step.placed_at
////   ├ ToAnotherMap ─▶ departures.begin (genesis_prime/unit/movement/departures)
////   └ Thrown       ─▶ step_on.begin (genesis_prime/unit/movement/step_on)
//// pad above ─▶ the cave's arrival marker      pad in the cave ─▶ 2 above the pad above
//// ```
////
//// - **On a pad** is within 4 m of it on the ground and 8 m above or below it: a marked
////   guess, bezgelor's `teleporters.ex` values. The height covers the arrival markers, 2 to
////   5 above their pads.
//// - **On a Jumpshroom** is within a sphere round a point above the unit, the middle of its
////   cap, sizes by creature from the step_on_spell table (bezgelor's). **On a dust devil**
////   is within its sphere round its foot, where the creature stands now.
//// - **A throw counts what its spell's QuestAdvanceObjective rows say**, each for a player
////   who passes the row's target apply prerequisite (`Spell4Effects` 90480 and Prerequisite
////   14656): the rows are aimed at the spell's area, which the thrown player is in.
//// - **On a ship's jump pad** is within its sphere, or aboard it: the pad is a platform, and
////   the client names the platform a player stands on.
//// - **It fires on the step in.** A player who arrives on the other end's pad is already on
////   it, so it moves nobody until the player walks off and back. Off is past the same 4 m:
////   this server's own guess, where bezgelor waits for 2 m more.
//// - **A landing in another world is a change of map**, as a zone exit's is: the player
////   leaves its map and joins the landing's. It asks that the player be alive and not already
////   leaving, and nothing of combat: no client row names a gate. The Core (World 1982,
////   WorldZone 2306) is entered this way, from WorldLocation2 33436 to 33753.
//// - **The arrival above** is 2 m above the pad, as the client's arrival markers lie above
////   their exit markers, so the player does not land inside the pad.
//// - **A teleporter pad's circle is smaller**, 2 m: the units of quest goals stand in a ring
////   round the same marker, 2.56 m out at WorldLocation2 33429, and a player who goes to one
////   of them must not be carried off.
//// - **A teleporter pad may carry one side alone**: a row with a Faction2 id moves only the
////   players of that faction, so a marker both sides share leads each one home. A row with
////   none moves every player, and a marker has either such a row or rows of one side.
//// - **What pairs a teleporter pad with its landing** differs by pad, and each stored row's
////   source says which: a QuestDirection entry names the pad and
////   `WorldZone.worldLocation2IdExit` the landing, or the pair or its way back is bezgelor's,
////   or it is the server's choice. The Nursery's hall is the server's choice both ways: the
////   Crumbling Floor above it (Creature2 52496) leads in, and the hall's arrival place out.
////
//// Failure table:
////
//// | What goes wrong | What happens | Where |
//// |---|---|---|
//// | A row's event or arrival marker has no row in the client's tables | The load stops, naming the row | `select` |
//// | A row's pads, event and arrival marker are not of one world | The load stops, naming the row | `select` |
//// | A teleporter row's marker has no row | The load stops, naming the row | `select_teleporters` |
//// | A teleporter row's faction is no player's | The load stops, naming the row | `select_teleporters` |
//// | A marker has a row for both sides and a row for one side | The load stops, naming the row for both | `select_teleporters` |
//// | The player is dead or already leaving the map | Nobody is moved | `walked` |
//// | The unit stepped on is no pad | Nobody is moved | `walked` |
//// | A second move onto a pad arrives before the client took the first | The client's moves are dropped until it has, so no step is seen | `in_world_move` |
//// | A player lands on the other end's pad | Nothing: only a step from off a pad fires | `walked` |
//// | The player dies between a step onto a pad to another world and the move | Nobody is moved, and the landing is dropped | `departures.due` |
//// | A step_on_spell row names a creature or a spell the client lacks, a spell with no throw, with no property change or with one that lasts no time, or a change the server cannot read | The load stops, naming the row | `select_step_ons` |
//// | A throw's spell holds a quest advance that cannot be read, adds nothing, waits a delay or asks the caster's state | The load stops, naming the row | `select_step_ons` |
//// | The player steps onto a pad to another world while the save of their camp is retried | The move is dropped, and they step off and on again | `character/travel_step` |

import genesis_prime/data/content/refusal
import genesis_prime/data/gap
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, type Faction2Id, Creature2Id, Faction2Id, PublicEventId,
  Spell4EffectsId, Spell4Id, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/cave_pads.{
  type Pads, type PlacePad, type StepOn, type ThrowAdvance, type ThrowChange,
  Pads, PlacePad, StepOn, ThrowAdvance, ThrowChange,
}
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/portal
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The table's name in the log and in a refusal.
pub const table = "cave_entrance"

/// The thrown creatures' table's name in the log and in a refusal.
pub const step_on_table = "step_on_spell"

/// The teleporter pads' table's name in the log and in a refusal.
pub const teleporter_table = "teleporter_pad"

/// How near a cave's pad a player stands on it, on the ground, in metres.
const cave_reach = 4.0

/// How near a teleporter pad's marker a player stands on it, on the ground, in metres.
const teleporter_reach = 2.0

/// How far above or below a pad a player still stands on it, in metres.
const half_height = 8.0

/// How far above the pad on the ground a player who leaves a cave arrives, in metres.
const arrival_rise = 2.0

/// One row of the cave_entrance table with its two pads' spawns, as the load reads it.
pub type Row {
  Row(
    public_event_id: Int,
    arrival_world_location2_id: Int,
    surface_spawn_id: Int,
    surface_world_id: Int,
    surface_zone_id: Int,
    surface_x: Float,
    surface_y: Float,
    surface_z: Float,
    cave_spawn_id: Int,
    cave_world_id: Int,
  )
}

/// One row of the teleporter_pad table: the pad's marker and the marker it leads to
/// (WorldLocation2 ids), and the Faction2 id of the one player faction it carries, or none
/// for both.
pub type TeleporterRow {
  TeleporterRow(
    from_world_location2_id: Int,
    to_world_location2_id: Int,
    faction_id: Option(Int),
  )
}

/// One row of the step_on_spell table: the creature a player steps on, its spell and the
/// sphere, its radius and the height of its centre above the unit.
pub type StepOnRow {
  StepOnRow(creature_id: Int, spell4_id: Int, height: Float, radius: Float)
}

/// Where a step onto a pad takes the player, by what the move there asks of the server.
pub type Carry {
  /// Another spot of the player's own map.
  WithinTheMap(place: Place)
  /// A place of another world, which the player leaves its map for.
  ToAnotherMap(place: Place)
  /// Into the air, by the cast of the unit stepped on, which stands at `place`.
  Thrown(unit_id: Int, place: Place, throw: StepOn)
}

/// The throws the rows make, by creature, or every row the load refuses.
pub fn select_step_ons(
  rows rows: List(StepOnRow),
  tables tables: table_store.Tables,
) -> Result(Dict(Creature2Id, StepOn), List(refusal.Refusal)) {
  let effects = spell_plan.effects_by_spell(tables:)
  all_or_refused(rows:, of: fn(row) { step_on_of(row:, tables:, effects:) })
  |> result.map(dict.from_list)
}

/// The row's creature with its throw, or the refusal of the rule the row breaks. `effects`
/// holds each spell's Spell4Effects rows in the order they take effect
/// (`spell_plan.effects_by_spell`).
fn step_on_of(
  row row: StepOnRow,
  tables tables: table_store.Tables,
  effects effects: Dict(Int, List(spell4_effects.Spell4Effects)),
) -> Result(#(Creature2Id, StepOn), refusal.Refusal) {
  let refused = fn(rule) {
    refusal.Refusal(
      table: step_on_table,
      row: refusal.RowId(row.creature_id),
      rule:,
    )
  }
  let spell = int.to_string(row.spell4_id)
  use _ <- result.try(
    creature2.get(tables:, id: Creature2Id(row.creature_id))
    |> result.replace_error(refused(
      "the client's Creature2 table has no such row",
    )),
  )
  use _ <- result.try(
    spell4.get(tables:, id: Spell4Id(row.spell4_id))
    |> result.replace_error(refused(
      "the client's Spell4 table has no row " <> spell,
    )),
  )
  let rows = dict.get(effects, row.spell4_id) |> result.unwrap([])
  let of_kind = fn(effect: spell4_effects.Spell4Effects, kind) {
    effect_kind.kind_of(effect_type: effect.effect_type) == kind
  }
  let changes = list.filter(rows, of_kind(_, effect_kind.PropertyModifier))
  use moves <- result.try(
    list.filter(rows, of_kind(_, effect_kind.ForcedMove))
    |> list.try_map(fn(effect) {
      forced_move.of_row(row: effect)
      |> result.map(fn(move) { #(effect.id, move.mover) })
      |> result.map_error(fn(error) {
        refused(forced_move.describe_error(error:))
      })
    }),
  )
  let throws =
    list.filter(moves, fn(move) { move.1 == forced_move.Launch })
    |> list.map(fn(move) { move.0 })
  use <- bool.guard(
    list.is_empty(throws),
    Error(refused(
      "Spell4 "
      <> spell
      <> " has no ForcedMove row that throws (kinds 11 to 15)",
    )),
  )
  use read <- result.try(
    list.try_map(changes, fn(effect) {
      change_of(tables:, spell4_id: row.spell4_id, effect:, refused:)
    }),
  )
  use <- bool.guard(
    list.is_empty(changes)
      || list.any(changes, fn(effect) { effect.duration_time == 0 }),
    Error(refused(
      "Spell4 "
      <> spell
      <> " changes no property, or one of its changes lasts no time",
    )),
  )
  use advances <- result.try(
    list.filter(rows, of_kind(_, effect_kind.QuestAdvance))
    |> list.try_map(fn(effect) { advance_of(tables:, effect:, refused:) }),
  )
  let id_of = fn(effect: spell4_effects.Spell4Effects) {
    Spell4EffectsId(effect.id)
  }
  Ok(#(
    Creature2Id(row.creature_id),
    StepOn(
      spell4_id: Spell4Id(row.spell4_id),
      height: row.height,
      radius: row.radius,
      effects: list.filter(rows, fn(effect) {
        list.contains(throws, effect.id)
        || of_kind(effect, effect_kind.PropertyModifier)
      })
        |> list.map(id_of),
      changes: read,
      advances:,
    ),
  ))
}

/// What a QuestAdvanceObjective row of a throw's spell counts for the thrown player, or the
/// refusal `refused` makes of why the server cannot: a row the plans refuse or leave out, one
/// with a delay, one behind a caster apply prerequisite, which would ask the unit stepped on,
/// or one aimed at that unit alone.
fn advance_of(
  tables tables: table_store.Tables,
  effect effect: spell4_effects.Spell4Effects,
  refused refused: fn(String) -> refusal.Refusal,
) -> Result(ThrowAdvance, refusal.Refusal) {
  let not_applied =
    refused(
      "Spell4Effects "
      <> int.to_string(effect.id)
      <> " holds a quest advance a throw cannot apply",
    )
  let reaches_the_player =
    spell_plan.aim_of(target_flags: effect.target_flags)
    |> result.map(fn(aim) { spell_plan.reaches_past_caster(aim:) })
  use <- bool.guard(reaches_the_player != Ok(True), Error(not_applied))
  use read <- result.try(
    spell_plan.quest_advance_of(tables:, effect:)
    |> result.map_error(fn(error) { refused(spell_plan.describe(error:)) }),
  )
  use row <- result.try(result.replace_error(read, not_applied))
  use <- bool.guard(row.delay_ms != 0, Error(not_applied))
  use gate <- result.try(case row.condition {
    spell_plan.Always -> Ok(None)
    spell_plan.GatedOnTarget(prerequisite: target) ->
      Ok(Some(prerequisite.id(prerequisite: target)))
    spell_plan.GatedOnCaster(..) | spell_plan.GatedOnCasterAndTarget(..) ->
      Error(not_applied)
  })
  Ok(ThrowAdvance(
    quest_id: row.quest_id,
    objective_index: row.objective_index,
    amount: row.amount,
    gate:,
  ))
}

/// What a UnitPropertyModifier row of a throw's spell changes on the thrown player, or the
/// refusal `refused` makes of why the server cannot apply it: a row the plans refuse, one
/// with a factor, or one that changes anything but a property's numbers.
fn change_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  effect effect: spell4_effects.Spell4Effects,
  refused refused: fn(String) -> refusal.Refusal,
) -> Result(ThrowChange, refusal.Refusal) {
  let not_applied =
    refused(
      "Spell4Effects "
      <> int.to_string(effect.id)
      <> " holds a change a throw cannot apply",
    )
  use read <- result.try(
    spell_plan.modifier_of(
      tables:,
      spell4_id:,
      effect:,
      condition: spell_plan.Always,
    )
    |> result.map_error(fn(error) { refused(spell_plan.describe(error:)) }),
  )
  use <- bool.guard(read.factor != None, Error(not_applied))
  case read.change {
    spell_plan.PropertyChange(modifier:)
    | spell_plan.StruckChange(modifier:, ..) ->
      case modifier {
        unit_properties.Change(property:, mode:, multiplier:, flat:, per_level:) ->
          Ok(ThrowChange(
            effect_id: Spell4EffectsId(effect.id),
            property:,
            mode:,
            multiplier:,
            flat:,
            per_level:,
            lasts_ms: effect.duration_time,
          ))
        unit_properties.Conversion(..) -> Error(not_applied)
      }
    spell_plan.LookChange(..) | spell_plan.AbsorbChange(..) ->
      Error(not_applied)
  }
}

/// The teleporter pads the rows make, or every row the load refuses.
pub fn select_teleporters(
  rows rows: List(TeleporterRow),
  tables tables: table_store.Tables,
) -> Result(List(PlacePad), List(refusal.Refusal)) {
  let one_sided =
    list.filter(rows, fn(row) { row.faction_id != None })
    |> list.map(fn(row) { row.from_world_location2_id })
    |> set.from_list
  all_or_refused(rows:, of: fn(row) { teleporter_of(row:, tables:, one_sided:) })
}

/// What every row makes, or the refusals of the rows that make nothing, each in row order.
fn all_or_refused(
  rows rows: List(row),
  of of: fn(row) -> Result(made, refusal.Refusal),
) -> Result(List(made), List(refusal.Refusal)) {
  let #(made, refusals) = list.map(rows, of) |> result.partition
  case refusals {
    [_, ..] -> Error(list.reverse(refusals))
    [] -> Ok(list.reverse(made))
  }
}

/// The caves' pads with the teleporter pads beside them, or every row either selection
/// refused.
pub fn with_teleporters(
  caves caves: Result(Pads, List(refusal.Refusal)),
  teleporters teleporters: Result(List(PlacePad), List(refusal.Refusal)),
) -> Result(Pads, List(refusal.Refusal)) {
  both(first: caves, second: teleporters, of: fn(pads, by_place) {
    Pads(..pads, by_place:)
  })
}

/// The pads with the throws beside them, or every row either selection refused.
pub fn with_step_ons(
  pads pads: Result(Pads, List(refusal.Refusal)),
  step_ons step_ons: Result(Dict(Creature2Id, StepOn), List(refusal.Refusal)),
) -> Result(Pads, List(refusal.Refusal)) {
  both(first: pads, second: step_ons, of: fn(pads, by_creature) {
    Pads(..pads, by_creature:)
  })
}

/// What two selections make together, or the refusals of both.
fn both(
  first first: Result(a, List(refusal.Refusal)),
  second second: Result(b, List(refusal.Refusal)),
  of of: fn(a, b) -> c,
) -> Result(c, List(refusal.Refusal)) {
  case first, second {
    Ok(first), Ok(second) -> Ok(of(first, second))
    Error(first), Error(second) -> Error(list.append(first, second))
    Error(refusals), Ok(_) -> Error(refusals)
    Ok(_), Error(refusals) -> Error(refusals)
  }
}

/// The row's pad and landing, or the refusal of the rule the row breaks. `one_sided` holds
/// the markers that a row of one side names.
fn teleporter_of(
  row row: TeleporterRow,
  tables tables: table_store.Tables,
  one_sided one_sided: Set(Int),
) -> Result(PlacePad, refusal.Refusal) {
  let refused = fn(rule) {
    refusal.Refusal(
      table: teleporter_table,
      row: refusal.RowId(row.from_world_location2_id),
      rule:,
    )
  }
  let marker = fn(location_id) {
    start_place.place_of_row(tables:, location_id:)
    |> result.replace_error(refused(
      "WorldLocation2 "
      <> int.to_string(location_id)
      <> " has no place the server can use",
    ))
  }
  use side <- result.try(case row.faction_id {
    None -> {
      use <- bool.guard(
        set.contains(one_sided, row.from_world_location2_id),
        Error(refused("its marker also has a row of one side")),
      )
      Ok(None)
    }
    Some(faction_id) ->
      player_faction.faction_of(faction_id:)
      |> result.map(fn(_) { Some(Faction2Id(faction_id)) })
      |> result.replace_error(refused(
        "Faction2 " <> int.to_string(faction_id) <> " is no player's faction",
      ))
  })
  use pad <- result.try(marker(row.from_world_location2_id))
  use landing <- result.try(marker(row.to_world_location2_id))
  Ok(PlacePad(pad:, landing:, side:))
}

/// The pads the rows make, or every row the load refuses.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(Pads, List(refusal.Refusal)) {
  all_or_refused(rows:, of: fn(row) { ends_of(row:, tables:) })
  |> result.map(fn(ends) {
    Pads(
      by_spawn: dict.from_list(list.flatten(ends)),
      by_place: [],
      by_creature: dict.new(),
    )
  })
}

/// Each pad of the row with the place it leads to, or the refusal of the rule the row
/// breaks.
fn ends_of(
  row row: Row,
  tables tables: table_store.Tables,
) -> Result(List(#(SpawnId, Place)), refusal.Refusal) {
  let refused = fn(rule) {
    refusal.Refusal(table:, row: refusal.RowId(row.public_event_id), rule:)
  }
  use event <- result.try(
    public_event.get(tables:, id: PublicEventId(row.public_event_id))
    |> result.replace_error(refused(
      "the client's PublicEvent table has no such row",
    )),
  )
  let location = int.to_string(row.arrival_world_location2_id)
  use arrival <- result.try(
    world_location2.get(
      tables:,
      id: WorldLocation2Id(row.arrival_world_location2_id),
    )
    |> result.try(fn(marker) { start_place.of_row(row: marker) })
    |> result.replace_error(refused(
      "WorldLocation2 " <> location <> " has no place the server can use",
    )),
  )
  use <- bool.guard(
    start_place.world_id(arrival) != event.world_id
      || row.surface_world_id != event.world_id
      || row.cave_world_id != event.world_id,
    Error(refused(
      "the pads and WorldLocation2 "
      <> location
      <> " are not all in the event's World "
      <> int.to_string(event.world_id),
    )),
  )
  use above <- result.try(
    start_place.place(
      world_id: row.surface_world_id,
      world_zone_id: row.surface_zone_id,
      x: row.surface_x,
      y: row.surface_y +. arrival_rise,
      z: row.surface_z,
      facing: start_place.unturned,
    )
    |> result.replace_error(refused("the pad above the cave is in no world")),
  )
  // The cave lies in the event's zone, and that zone starts the event. The client files two of
  // the arrival markers (events 265 and 268) under a zone of the ground above.
  let in_the_cave =
    start_place.in_zone(place: arrival, world_zone_id: event.world_zone_id)
  Ok([
    #(SpawnId(row.surface_spawn_id), in_the_cave),
    #(SpawnId(row.cave_spawn_id), above),
  ])
}

/// Whether a move of the player's can step onto anything: not while they are dead, and not
/// once they are leaving the map.
pub fn may_step(entered entered: unit_state.State) -> Bool {
  player_life.state(life: entered.life) != player_life.Dead
  && entered.departing == None
}

/// Where the player's move from `from` to `to` takes them: by the shown unit that throws and
/// that the move boarded, or by the shown cave pad or creature that throws, or the teleporter
/// pad, that it stepped onto. `now_ms` is when a creature that moves is looked at.
pub fn walked(
  entered entered: unit_state.State,
  pads pads: Pads,
  from from: movement.State,
  to to: movement.State,
  now_ms now_ms: Int,
) -> Option(Carry) {
  use <- bool.guard(!may_step(entered:), None)
  boarded(entered:, pads:, from:, to:)
  |> result.lazy_or(fn() {
    // The place held while aboard is where the player boarded, not where the ride took them.
    let rode = movement.aboard(state: from) != None
    let from = movement.place(state: from)
    let to = movement.place(state: to)
    use <- bool.guard(from == to, Error(Nil))
    use <- result.lazy_or(shown_step(
      entered:,
      pads:,
      from:,
      to:,
      now_ms:,
      throws: !rode,
    ))
    teleporter_landing(
      pads:,
      side: Faction2Id(entered.unit.tail.faction_id),
      from:,
      to:,
    )
    |> result.map(carried(_, to:))
  })
  |> option.from_result
}

/// The throw of the unit the move took the player aboard. A ship's jump pad is a platform: the
/// client sends the places of a player on it in the pad's own frame (`opcode.0x637.kind_1`),
/// so the player's place in the world stays where the last step beside it was, which may be
/// outside the pad's sphere.
fn boarded(
  entered entered: unit_state.State,
  pads pads: Pads,
  from from: movement.State,
  to to: movement.State,
) -> Result(Carry, Nil) {
  let platform = fn(state) {
    movement.aboard(state:)
    |> option.map(fn(aboard) { aboard.0 })
    |> option.to_result(Nil)
  }
  use unit_id <- result.try(platform(to))
  use <- bool.guard(platform(from) == Ok(unit_id), Error(Nil))
  case dict.get(entered.shown, unit_id) {
    Ok(shown.ShownObject(creature_id:, place:, ..)) ->
      dict.get(pads.by_creature, creature_id)
      |> result.map(Thrown(unit_id:, place:, throw: _))
    _ -> Error(Nil)
  }
}

/// The move to `place` for a player who is in the world of `to`.
fn carried(place place: Place, to to: Place) -> Carry {
  use <- bool.guard(
    start_place.world_id(place) != start_place.world_id(to),
    ToAnotherMap(place:),
  )
  WithinTheMap(place:)
}

/// What the move stepped onto among the units the player is shown: the other end of a
/// cave's pad, or, where the move can throw, the throw of a Jumpshroom or a dust devil. A
/// move that leaves a platform throws nobody.
fn shown_step(
  entered entered: unit_state.State,
  pads pads: Pads,
  from from: Place,
  to to: Place,
  now_ms now_ms: Int,
  throws throws: Bool,
) -> Result(Carry, Nil) {
  dict.to_list(entered.shown)
  |> list.find_map(fn(entry) {
    let #(unit_id, one) = entry
    use creature_id <- result.try(shown.creature_of(one))
    use spawn_id <- result.try(shown.spawn_of(one))
    // The place of a moving creature is worked out only for a unit that carries.
    use #(reach, carry) <- result.try(
      case
        dict.get(pads.by_spawn, spawn_id),
        dict.get(pads.by_creature, creature_id)
      {
        Ok(other_end), _ ->
          Ok(#(Cylinder(cave_reach), fn(_) { carried(place: other_end, to:) }))
        Error(Nil), Ok(throw) if throws ->
          Ok(
            #(Sphere(radius: throw.radius, height: throw.height), Thrown(
              unit_id:,
              place: _,
              throw:,
            )),
          )
        Error(Nil), _ -> Error(Nil)
      },
    )
    use place <- result.try(shown.place_of(
      picture: entered.shown,
      unit_id:,
      now_ms:,
    ))
    use <- bool.guard(!stepped_onto(pad: place, reach:, from:, to:), Error(Nil))
    Ok(carry(place))
  })
}

/// The landing of the teleporter pad the move stepped onto, a pad of the player's world that
/// carries the player's side.
fn teleporter_landing(
  pads pads: Pads,
  side side: Faction2Id,
  from from: Place,
  to to: Place,
) -> Result(Place, Nil) {
  list.find_map(pads.by_place, fn(teleporter) {
    let same_world =
      start_place.world_id(teleporter.pad) == start_place.world_id(to)
    let stepped_on =
      stepped_onto(
        pad: teleporter.pad,
        reach: Cylinder(teleporter_reach),
        from:,
        to:,
      )
    let carries = teleporter.side == None || teleporter.side == Some(side)
    case carries && same_world && stepped_on {
      True -> Ok(teleporter.landing)
      False -> Error(Nil)
    }
  })
}

/// The space round a pad in which a player stands on it.
pub type Reach {
  /// Within `radius` of the pad on the ground and `half_height` above or below it.
  Cylinder(radius: Float)
  /// Within `radius` of the point `height` above the unit.
  Sphere(radius: Float, height: Float)
}

/// Whether the move went from off the pad to on it. A move through a sphere counts wherever
/// it ends: a rider or a thrown player crosses a cap between two of the client's moves.
pub fn stepped_onto(
  pad pad: Place,
  reach reach: Reach,
  from from: Place,
  to to: Place,
) -> Bool {
  case reach {
    Cylinder(radius:) -> {
      let on = portal.within(centre: pad, place: _, radius:, half_height:)
      !on(from) && on(to)
    }
    Sphere(radius:, height:) -> {
      let centre =
        start_place.moved(
          place: pad,
          x: start_place.x(pad),
          y: start_place.y(pad) +. height,
          z: start_place.z(pad),
        )
      let on = fn(place) {
        start_place.squared_distance(centre, place) <=. radius *. radius
      }
      !on(from) && on(nearest(to: centre, start: from, end: to))
    }
  }
}

/// The point of the straight move from `start` to `end` that lies nearest to the place.
fn nearest(to to: Place, start start: Place, end end: Place) -> Place {
  let along = fn(axis: fn(Place) -> Float) { axis(end) -. axis(start) }
  let toward = fn(axis) { along(axis) *. { axis(to) -. axis(start) } }
  let share =
    { toward(start_place.x) +. toward(start_place.y) +. toward(start_place.z) }
    /. start_place.squared_distance(start, end)
  let share = float.clamp(share, min: 0.0, max: 1.0)
  let at = fn(axis) { axis(start) +. share *. along(axis) }
  start_place.moved(
    place: end,
    x: at(start_place.x),
    y: at(start_place.y),
    z: at(start_place.z),
  )
}

/// What the server does not know of the teleporter pads, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Teleporter pads",
      missing: "The pad of the Strange Glade into the Luminai complex (WorldLocation2 32354) carries every player, though the client shows it lit only from the last goal of quest 7760 (Prerequisite 28898).",
    ),
    gap.Entry(
      area: "Teleporter pads",
      missing: "Where these teleporter pads of World 1061 lead is not known, so they move nobody: WorldLocation2 33443 on Phagelab Level 3, 33361 and 33367 on Core Floor 3, and the teleporters of the map with no marker (three on Level 1, one on Level 2, one on Core Floor 2 and one in the Bio-Mech Facility).",
    ),
    gap.Entry(
      area: "Teleporter pads",
      missing: "No record names the ways back of the pads between the pod, the Divergence, the Phagelabs' levels, the Core's floors and The Core, or out of Exo-Lab 71 on Everstar Grove or Exo-Lab XC42 in Malgrave, or of the pads of the quests of levels 8 to 17 and of the three sim cores: that each goes both ways is the server's choice.",
    ),
    gap.Entry(
      area: "Teleporter pads",
      missing: "The Crumbling Floor above the Nursery (WorldLocation2 40798) does not break and the Surface Portal does nothing when pressed: walking onto the floor leads into the hall, and walking onto the hall's arrival place leads out.",
    ),
    gap.Entry(
      area: "Teleporter pads",
      missing: "The portal that opens after Elyona dies (Creature2 59947) does not stand, so the way out of the Genesis Chamber is back through the pads.",
    ),
  ]
}
