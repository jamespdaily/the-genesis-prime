//// The height a stored creature starts at: its row's, put on the ground under it when the row
//// is within 2 of it.
////
//// Stub: no row is put on the ground yet.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_ground_path.{type Height}
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/creature/static_object.{type StaticObject}

/// Why a row stands at the height it does.
pub type Standing {
  /// Within 2 of the ground and nothing exempts it: the ground's height.
  OnTheGround
  /// Placed on a prop (`world_object_id` is not 0): its own height.
  OnAProp
  /// Over another started unit: its own height.
  OverAUnit
  /// More than 2 above the ground: its own height.
  FarAbove
  /// More than 2 below the ground: its own height.
  FarBelow
  /// No ground under it: its own height.
  NoGroundHere
}

/// The places the other started units of a world are at, found by cell.
pub opaque type Units {
  Units
}

/// The places of a world's started units, whose rows' heights are the stored ones.
pub fn units(places _places: List(Place)) -> Units {
  Units
}

/// Why the place stands at the height it does.
pub fn standing(
  height _height: Height,
  units _units: Units,
  place _place: Place,
  world_object_id _world_object_id: Int,
) -> Standing {
  OnTheGround
}

/// The spawns of one world with each one's place put on the ground as its `standing` says.
pub fn grounded(
  height _height: Height,
  spawns spawns: List(Spawn),
  objects _objects: List(StaticObject),
) -> List(Spawn) {
  spawns
}
