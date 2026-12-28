//// Which ways back a dead player is offered (`offered`), and what the client's 0x15a does
//// with one: the player's own unit, a choice the last
//// 0x1b3 offered and 0 bring it back at full health and full shield where its body lies
//// (genesis_prime/unit/life/player_life `came_back`); the Holocrypt and Exit Instance
//// choices also ask the connection to move it. Anything else is refused with no change
//// (`opcode.0x15a`, `death.server_choices`).
////
//// - **The open world** offers Wake Here and the Holocrypt, the two built.
//// - **A built dungeon** (genesis_prime/data/world/dungeon) offers the Holocrypt and Exit
////   Instance, which goes to the dungeon's return place (`opcode.0x1b3.exit_instance`).
////   It has no Wake Here, so a player cannot wake beside what killed it: this project's
////   marked guess.
//// - **A dungeon not built** offers the Holocrypt alone: it has no return place.

import genesis_prime/data/message/choose_resurrection.{type ChooseResurrection}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/unit/life/player_life.{type Effect, type Life, Alive}
import gleam/bool
import gleam/int
import gleam/list

/// How the player comes back, from 0x15a's choice (`lua.GameLib.RezType`).
pub type Choice {
  /// 1: where the body lies.
  WakeHere
  /// 2: at the Holocrypt place.
  Holocrypt
  /// 32: outside the dungeon, at its return place.
  ExitInstance
  /// Any other value: 4 a caster's resurrection, or one no button sends;
  /// none is offered.
  OtherChoice(value: Int)
}

/// The choices offered to a dead player whose body lies at `body`: what 0x1b3 shows and
/// what a 0x15a is checked against.
pub fn offered(
  tables tables: table_store.Tables,
  body body: Place,
) -> List(Choice) {
  let world_id = start_place.world_id(body)
  case
    dungeon.by_world(tables:, world_id:),
    dungeon.is_dungeon(tables:, world_id:)
  {
    Ok(_), _ -> [Holocrypt, ExitInstance]
    Error(Nil), True -> [Holocrypt]
    Error(Nil), False -> [WakeHere, Holocrypt]
  }
}

/// The choices as 0x1b3's flags, which are the values 0x15a sends back
/// (`lua.GameLib.RezType`).
pub fn flags(choices choices: List(Choice)) -> Int {
  list.fold(choices, 0, fn(bits, choice) {
    int.bitwise_or(bits, choice_value(choice:))
  })
}

/// Why a 0x15a is refused. A refusal changes nothing: `Unit:Resurrect` sends any
/// unit, choice and value a script gives it (`0x140659070`), so each is the
/// client's own code, and the Death addon sends none of them.
pub type Refusal {
  /// The unit is not the player's own: the ghost's, or any other.
  NotThePlayer(unit_id: Int)
  /// The choice is not one the last 0x1b3 offered.
  NotOffered(choice: Choice)
  /// The player is alive.
  NotDead
  /// The third value is not 0, which the Death addon always sends.
  NonzeroValue(value: Int)
}

/// What the client's 0x15a does: a choice offered, for the
/// player's own unit `unit_id`, while dead and with 0 brings the player back at
/// full health where its body lies, and for the Holocrypt or Exit Instance asks the
/// connection to move it. Anything else is refused and changes nothing.
pub fn take(
  life life: Life,
  chosen chosen: ChooseResurrection,
  unit_id unit_id: Int,
  offered offered: List(Choice),
) -> Result(#(Life, List(Effect)), Refusal) {
  use <- bool.guard(
    when: player_life.state(life:) == Alive,
    return: Error(NotDead),
  )
  use <- bool.guard(
    when: chosen.unit_id != unit_id,
    return: Error(NotThePlayer(unit_id: chosen.unit_id)),
  )
  use <- bool.guard(
    when: chosen.caster_unit_id != 0,
    return: Error(NonzeroValue(value: chosen.caster_unit_id)),
  )
  let choice = choice(value: chosen.choice)
  use <- bool.guard(
    when: !list.contains(offered, choice),
    return: Error(NotOffered(choice:)),
  )
  case choice {
    WakeHere -> {
      let #(life, effects) = player_life.came_back(life:)
      Ok(#(life, list.append(effects, [player_life.TellMap(alive: True)])))
    }
    Holocrypt -> {
      let #(life, effects) = player_life.came_back(life:)
      Ok(#(life, list.append(effects, [player_life.GoToHolocrypt])))
    }
    ExitInstance -> Ok(exit_instance(life:))
    OtherChoice(..) -> Error(NotOffered(choice:))
  }
}

/// What Exit Instance does to a dead player: it comes back and goes outside.
pub fn exit_instance(life life: Life) -> #(Life, List(Effect)) {
  let #(life, effects) = player_life.came_back(life:)
  #(life, list.append(effects, [player_life.GoOutside]))
}

/// The choice 0x15a's 7 bits name.
fn choice(value value: Int) -> Choice {
  case value {
    1 -> WakeHere
    2 -> Holocrypt
    32 -> ExitInstance
    other -> OtherChoice(value: other)
  }
}

/// A sentence that says why a 0x15a was refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotThePlayer(unit_id:) ->
      "a 0x015A names unit "
      <> int.to_string(unit_id)
      <> ", which is not the player's own"
    NotOffered(choice:) ->
      "a 0x015A chooses "
      <> int.to_string(choice_value(choice:))
      <> ", which the window did not offer"
    NotDead -> "a 0x015A came while the player is alive"
    NonzeroValue(value:) ->
      "a 0x015A carries the value "
      <> int.to_string(value)
      <> " where the Death addon sends 0"
  }
}

/// The value 0x15a carries for a choice.
fn choice_value(choice choice: Choice) -> Int {
  case choice {
    WakeHere -> 1
    Holocrypt -> 2
    ExitInstance -> 32
    OtherChoice(value:) -> value
  }
}
