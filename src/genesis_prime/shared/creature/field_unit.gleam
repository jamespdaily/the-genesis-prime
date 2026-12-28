//// The unit a boss's ground field stands at.

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/static_object

/// What a field's unit is made of.
pub type FieldUnit {
  FieldUnit(creature_id: Creature2Id, display_info_id: Int, faction_id: Int)
}

/// Message 0x262 for the unit.
pub fn create(
  unit _unit: FieldUnit,
  unit_id _unit_id: Int,
  place _place: Place,
  server_time_estimate_start _server_time_estimate_start: Int,
) -> static_object.Created {
  panic as "stub: the field unit's create is not built"
}
