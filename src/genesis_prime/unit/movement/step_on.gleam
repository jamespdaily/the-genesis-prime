//// The throw of a creature a player steps on, such as a Jumpshroom.

import genesis_prime/data/gap
import genesis_prime/data/world/cave_pads.{type StepOn}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{type Now, type TimerId}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}

/// Whether the timer is one of this rule's.
pub fn owns(timer _timer: TimerId) -> Bool {
  False
}

/// The player stepped onto the unit `unit_id` at `place`.
pub fn begin(
  entered entered: unit_state.State,
  unit_settings _unit_settings: UnitSettings,
  now _now: Now,
  unit_id _unit_id: Int,
  place _place: Place,
  throw _throw: StepOn,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}

/// The timer of a throw fired.
pub fn due(
  entered entered: unit_state.State,
  unit_settings _unit_settings: UnitSettings,
  now _now: Now,
  timer _timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}

/// What the server does not know of the throws, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
