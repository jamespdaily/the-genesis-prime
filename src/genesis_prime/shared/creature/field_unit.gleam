//// The unit a boss's ground field stands at: an invisible static unit at the spot, which the
//// field's 0x7ff names as its primary target, so the client draws the field's art and
//// circles there and not on a player (`Spell4Base.creature2IdPositionalAoe`). It has no
//// process and no fight: the creature's fight tells its viewers when it stands and when it
//// is gone, and each viewer writes it.
////
//// ```
//// fight ── FieldStood ─▶ viewer: 0x262, type 10 (`opcode.0x262.simple`)
////       ── CastStarted ─▶ viewer: 0x7ff on the unit
////       ── CastFinished, FieldGone ─▶ viewer: 0x7fe, 0x355
//// ```

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/static_object.{type StaticObject}
import gleam/option.{None}

/// What a field's unit is made of: the creature the field's Spell4Base names, the display
/// of its group and its faction.
pub type FieldUnit {
  FieldUnit(creature_id: Creature2Id, display_info_id: Int, faction_id: Int)
}

/// The CreationTypeEnum of each creature a field's unit is made of: unit type 10.
pub const creation_type = 10

/// Message 0x262 for the unit `unit_id` at `place`, as a static object of type 10, which the
/// client never creates dead, with no health and no level (`opcode.0x262.simple`).
pub fn create(
  unit unit: FieldUnit,
  unit_id unit_id: Int,
  place place: Place,
  server_time_estimate_start server_time_estimate_start: Int,
) -> static_object.Created {
  static_object.create(
    object: object_of(unit:, place:),
    unit_id:,
    stand: None,
    server_time_estimate_start:,
  )
}

/// The unit as the static object the 0x262 is built from.
fn object_of(unit unit: FieldUnit, place place: Place) -> StaticObject {
  static_object.StaticObject(
    // No spawn makes it, and the 0x262 carries no spawn.
    id: SpawnId(0),
    unit_type: static_object.Simple,
    creature_id: unit.creature_id,
    place:,
    level: None,
    health: None,
    faction_id: unit.faction_id,
    base_faction_id: unit.faction_id,
    display_info_id: unit.display_info_id,
    outfit_info_id: 0,
    checklist_index: 0,
    world_object_id: 0,
    world_socket_id: 0,
    visibility: None,
  )
}
