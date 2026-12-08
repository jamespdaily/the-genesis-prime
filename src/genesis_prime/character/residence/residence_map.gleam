//// Which map a character joins by the residence it holds, and what a `!go` does about it.
////
//// Stub: every holder joins instance 1 and a `!go` never refuses; the rule comes with the code.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/store/store
import gleam/option.{type Option, None, Some}

/// The Skyplot's World, HousingMapInfo 1's world.
pub const skyplot_world_id = 1229

/// The type of the player's own residence in the 0x04DF record.
pub const own_residence_type = 1

/// The map a character joins at `place`.
pub fn map_of(
  place place: Place,
  residence residence: Option(store.HeldResidence),
) -> MapId {
  let instance = case residence {
    Some(_) -> 1
    None -> 0
  }
  MapId(world_id: start_place.world_id(place), instance:)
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

/// What a `!go` to `place` does for a character in the map `current` holding `residence`.
pub fn go_outcome(
  current current: MapId,
  place place: Place,
  residence _residence: Option(store.HeldResidence),
) -> GoOutcome {
  case start_place.world_id(place) == current.world_id {
    True -> Stays
    False -> Leaves
  }
}
