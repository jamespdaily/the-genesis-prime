//// The sprint on the game connection (genesis_prime/shared/spell/sprint). A stub: it carries out nothing yet.

import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/spell/sprint
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/state as unit_state

/// What an input of the sprint rule does to the unit.
pub fn took(
  entered entered: unit_state.State,
  rules _rules: UnitRules,
  now _now: Now,
  input _input: sprint.Input,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}
