//// The unit's timers: which family owns a timer's id, and what the unit does when the timers
//// of its core fire. A stub: it owns no id and takes no timer.

import genesis_prime/step.{type Now, type TimerId}
import genesis_prime/unit/message.{type Timer}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/state as unit_state

/// The family that owns `timer`, or `Error(Nil)` when no family of the unit does.
pub fn of(timer _timer: TimerId) -> Result(Timer, Nil) {
  Error(Nil)
}

/// What the unit does when its timer `timer` fires and the core takes it.
pub fn fired(
  entered _entered: unit_state.State,
  rules _rules: UnitRules,
  now _now: Now,
  timer _timer: Timer,
) -> Result(#(unit_state.State, List(Out)), Nil) {
  Error(Nil)
}
