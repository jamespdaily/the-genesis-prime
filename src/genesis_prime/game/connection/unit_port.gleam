//// The host's port to the unit (the Design of #1483, 3.1): the one module of the host that
//// imports the unit's state and its taker, so the rest of the host holds the unit as a value it
//// passes on and asks by message, and the unit can become a process of its own without a
//// decision of the host changing (`code_rule/unit_port_test`). It has no session: the session's
//// own module names the unit through it and takes the unit's report by a message, as the
//// save's pull does.
////
//// ```
//// host ─ input ─▶ take(unit, rules, now) ─▶ #(unit, List(Out))   (genesis_prime/unit/take)
//// ```
////
//// - **A unit that stops with no last message is the unit's loss**: one that has not begun and
////   ends or fails does, and `take` adds `UnitLost` for the character, as the host will take
////   the end of its watch once the unit is a process (`character/last_message`).
//// - **What the character reads of the unit** is `facts_of`; what the next stay goes on from is
////   `counters`.

import genesis_prime/character/last_message
import genesis_prime/character/message as character_message
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/connection/report as connection_report
import genesis_prime/shared/unit_carried
import genesis_prime/shared/unit_facts
import genesis_prime/step.{type Now}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/stage
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import gleam/list
import gleam/option.{None}
import gleam/result

/// The unit as the host holds it: a value the host passes on and reads through this module, so the
/// unit can become a process of its own without a decision of the host changing.
pub type Unit =
  unit_state.State

/// The unit after `input`, and what it does, in order (genesis_prime/unit/take). A unit that stops
/// with no last message is the unit's loss: the character is told `UnitLost`.
pub fn take(
  state state: Unit,
  rules rules: UnitRules,
  now now: Now,
  input input: unit_message.Input,
) -> #(Unit, List(Out)) {
  let #(next, outs) = unit_take.take(state:, rules:, now:, input:)
  case state.stage, next.stage, list.any(outs, with_a_last_message) {
    stage.Stopped, _, _ -> #(next, outs)
    stage.Entering(..), stage.Stopped, False
    | stage.Entered, stage.Stopped, False
    | stage.Ended, stage.Stopped, False
    -> #(
      next,
      list.append(outs, [
        out.ToCharacter(message: character_message.UnitLost(from: next.address)),
      ]),
    )
    stage.Entering(..), _, _ | stage.Entered, _, _ | stage.Ended, _, _ -> #(
      next,
      outs,
    )
  }
}

/// Whether an out tells the character the unit has ended.
fn with_a_last_message(out out: Out) -> Bool {
  case out {
    out.ToCharacter(message) -> result.is_ok(last_message.from_unit(message:))
    out.Write(..)
    | out.TellMap(..)
    | out.TellMove(..)
    | out.StartTimer(..)
    | out.CancelTimer(..)
    | out.Log(..)
    | out.End(..) -> False
  }
}

/// What the character's rules read of the unit at `now` (genesis_prime/unit/state `facts_of`).
pub fn facts_of(entered entered: Unit, now now: Now) -> unit_facts.Facts {
  unit_state.facts_of(entered:, now:)
}

/// What the unit leaves for the next stay (genesis_prime/unit/state `carried`).
pub fn counters(entered entered: Unit) -> unit_carried.Carried {
  unit_state.carried(entered:)
}

/// The unit with the cast state the creatures were last told of (`creatures_settled`).
pub fn with_cast(entered entered: Unit, cast cast: cast_state.State) -> Unit {
  unit_state.State(..entered, cast:)
}

/// The unit with no landing kept, as a development command's move clears it.
pub fn without_landing(entered entered: Unit) -> Unit {
  unit_state.State(..entered, departing: None)
}

/// What a unit that has stopped answers to the pull `request`: nothing, as `take` gives it, so
/// while the host still holds the unit it gives the report of the state the unit stopped in, and
/// the character saves the place a failed unit last stood at.
pub fn stopped_report(
  entered entered: Unit,
  request request: Int,
) -> #(Unit, character_message.Message) {
  case connection_report.pulled(entered:, request:) {
    #(entered, [out.ToCharacter(message:)]) -> #(entered, message)
    #(_, _) ->
      panic as "a report answers a pull with its report and nothing else"
  }
}
