//// What the client's 0x15a does to a dead player: the player's own unit, a choice the last
//// 0x1b3 offered and 0 bring it back at full health and full shield where its body lies
//// (genesis_prime/unit/life/player_life `came_back`); the Holocrypt choice also asks the
//// connection to move it. Anything else is refused with no change
//// (`opcode.0x15a`, `death.server_choices`).

import genesis_prime/data/message/choose_resurrection.{type ChooseResurrection}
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
  /// Any other value: 4 a caster's resurrection, 32 Exit Instance, or one no
  /// button sends; none is offered.
  OtherChoice(value: Int)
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
/// full health where its body lies, and for the Holocrypt asks the connection to
/// move it. Anything else is refused and changes nothing.
pub fn take(
  life life: Life,
  chosen chosen: ChooseResurrection,
  unit_id unit_id: Int,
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
  case choice(value: chosen.choice) {
    WakeHere -> {
      let #(life, effects) = player_life.came_back(life:)
      Ok(#(life, list.append(effects, [player_life.TellMap(alive: True)])))
    }
    Holocrypt -> {
      let #(life, effects) = player_life.came_back(life:)
      Ok(#(life, list.append(effects, [player_life.GoToHolocrypt])))
    }
    OtherChoice(..) as other -> Error(NotOffered(choice: other))
  }
}

/// The choice 0x15a's 7 bits name.
fn choice(value value: Int) -> Choice {
  case value {
    1 -> WakeHere
    2 -> Holocrypt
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
    OtherChoice(value:) -> value
  }
}
