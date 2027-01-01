//// The quest goals a player meets by moving through a creature.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/touch_goal.{type TouchGoal}
import genesis_prime/shared/quest/objective_event
import genesis_prime/unit/state as unit_state

/// What the move from `from` to `to` touched.
pub fn crossed(
  entered _entered: unit_state.State,
  tables _tables: table_store.Tables,
  goals _goals: List(TouchGoal),
  from _from: Place,
  to _to: Place,
  now_ms _now_ms: Int,
) -> List(objective_event.Event) {
  []
}
