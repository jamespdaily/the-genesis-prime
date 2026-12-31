//// The pads of the hidden caves as the content load makes them
//// (genesis_prime/unit/movement/pad): a type of data, so a connection can hold it.

import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import gleam/dict.{type Dict}

/// Where each pad puts a player who steps on it: a hidden cave's pad by its spawn, and a
/// teleporter pad of the client's map by its place.
pub type Pads {
  Pads(by_spawn: Dict(SpawnId, Place), by_place: List(PlacePad))
}

/// A teleporter pad of the client's map and the place it leads to, in one world.
pub type PlacePad {
  PlacePad(pad: Place, landing: Place)
}
