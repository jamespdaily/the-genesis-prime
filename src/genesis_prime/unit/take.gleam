//// The unit's taker: the one function that decides every input of the unit.

import genesis_prime/step.{type Now}
import genesis_prime/unit/message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/state as unit_state

/// The unit after `input`, and what it does, in order.
pub fn take(
  state _state: unit_state.State,
  rules _rules: UnitRules,
  now _now: Now,
  paused _paused: Bool,
  input _input: message.Input,
) -> #(unit_state.State, List(Out)) {
  panic as "the unit's taker is not written"
}
