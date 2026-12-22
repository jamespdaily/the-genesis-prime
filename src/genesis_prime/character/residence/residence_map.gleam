//// Which map a character joins by the residence it holds, and what a `!go` does about it.
////
//// ```
//// place in the Skyplot, residence held  ─▶ MapId(1229, residence id)
//// place in the Skyplot, no residence    ─▶ no map (a `!go` is refused)
//// any other place                       ─▶ MapId(world, 0)
//// ```
////
//// - The client keeps no map of its own for a residence: a map change is its world change
////   (`opcode.0xad`), so the server picks the map. The map registry starts one map per
////   `MapId`, so the residence id as the instance gives each residence its own map. It is this
////   project's marked guess: no table or recording names an instance.
//// - Instance 0, for a place outside the Skyplot or a character with no residence, is the open
////   world's one map. It is this project's marked guess: no table or recording names an
////   instance.
//// - The Skyplot's world id is the one `skyplot_property` finds in the tables; a test holds the
////   two equal.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/store/store
import gleam/option.{type Option, None, Some}

/// The Skyplot's World, HousingMapInfo 1's world.
pub const skyplot_world_id = 1229

/// The type of the player's own residence in the 0x04DF record. The client reads 5 as a
/// community residence, 2 as one that takes contributions and 3 as one that skips the distance
/// logic; 0, 1 and 4 act alike for an owner. 1 is bezgelor's value for an owned house, taken as
/// this project's marked guess.
pub const own_residence_type = 1

/// The map a place and a residence give: the residence's own map for a place in the Skyplot,
/// else the open world's map.
fn map_in(
  world_id world_id: Int,
  residence residence: Option(store.HeldResidence),
) -> Option(MapId) {
  case world_id == skyplot_world_id, residence {
    True, Some(held) -> Some(MapId(world_id:, instance: held.residence_id))
    True, None -> None
    False, _ -> Some(MapId(world_id:, instance: 0))
  }
}

/// The map a character joins at `place`. A place in the Skyplot with no residence joins
/// instance 0 (a marked guess): a `!go` refuses that case, so only a stored place can reach it.
pub fn map_of(
  place place: Place,
  residence residence: Option(store.HeldResidence),
  character_id _character_id: Int,
  dungeon _dungeon: Bool,
) -> MapId {
  let world_id = start_place.world_id(place)
  case map_in(world_id:, residence:) {
    Some(map) -> map
    None -> MapId(world_id:, instance: 0)
  }
}

/// What a `!go` to a place does for a character in a map.
pub type GoOutcome {
  /// One system line and no move.
  Refused
  /// The player is placed in the map it is in.
  Stays
  /// The player leaves the map for the map of the place.
  Leaves
}

/// What a `!go` to `place` does for a character in the map `current` holding `residence`: it
/// is refused when the place is in the Skyplot and there is no residence, stays when the map the
/// character would join is the map it is in, and otherwise leaves it.
pub fn go_outcome(
  current current: MapId,
  place place: Place,
  residence residence: Option(store.HeldResidence),
  character_id _character_id: Int,
  dungeon _dungeon: Bool,
) -> GoOutcome {
  case map_in(world_id: start_place.world_id(place), residence:) {
    None -> Refused
    Some(map) if map == current -> Stays
    Some(_) -> Leaves
  }
}
