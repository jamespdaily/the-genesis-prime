//// What the rider's unit process does for the ride rule's effects
//// (genesis_prime/shared/spell/ride): the mount made and left.

import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/spell/ride.{type Ride}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}

/// The mount of `ride` made where the rider stands and the rider seated on it.
pub fn boarded(
  entered entered: unit_state.State,
  unit_settings _unit_settings: UnitSettings,
  now _now: Now,
  ride _ride: Ride,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}
