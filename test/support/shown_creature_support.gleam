//// The creatures the sight tests put in a viewer's picture (`genesis_prime/unit/sight/shown`):
//// one creature that holds a face and a yaw, and the reading of the yaw it holds.

import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_turn.{type Face}
import genesis_prime/unit/sight/shown.{ShownCreature}
import gleam/dict
import gleam/option.{type Option, None, Some}
import support/place_support

/// A yaw no bearing is (a bearing is within one half turn), which a test's creature holds until a
/// pass stamps it: a creature that still holds it was not resolved.
pub const unresolved = 9.0

/// A living creature standing at `at`, as its 0x262 news gives it, with the face and the held
/// yaw stated.
pub fn a_creature(
  at at: Place,
  face face: Option(Face),
  faced_yaw faced_yaw: Option(Float),
) -> shown.Shown {
  ShownCreature(
    spawn_id: SpawnId(1),
    creature_id: Creature2Id(73_464),
    faction_id: 0,
    checklist_index: 0,
    path: creature_path.Standing(at:),
    life: 4,
    alive: True,
    hit_radius: 3.0,
    attackable: Attackable(exile: True, dominion: True),
    hostile_to: Hostile(exile: False, dominion: False),
    area_pickable: True,
    in_combat: False,
    held: [],
    unit_states: [],
    face:,
    faced_yaw:,
  )
}

/// A static object of no particular creature, standing at the origin.
pub fn an_object() -> shown.Shown {
  shown.ShownObject(
    spawn_id: SpawnId(2),
    creature_id: Creature2Id(26_462),
    faction_id: 0,
    checklist_index: 0,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    ),
    hit_radius: 0.5,
    hostile_to: Hostile(exile: False, dominion: False),
  )
}

/// A creature standing at `at` that faces `face` and holds the yaw `unresolved`.
pub fn facing(at at: Place, face face: Face) -> shown.Shown {
  a_creature(at:, face: Some(face), faced_yaw: Some(unresolved))
}

/// The yaw the creature at `unit_id` holds, or none for a unit that is not a creature or holds
/// none.
pub fn held_yaw(
  picture picture: shown.Picture,
  unit_id unit_id: Int,
) -> Option(Float) {
  case dict.get(picture, unit_id) {
    Ok(ShownCreature(faced_yaw:, ..)) -> faced_yaw
    _ -> None
  }
}
