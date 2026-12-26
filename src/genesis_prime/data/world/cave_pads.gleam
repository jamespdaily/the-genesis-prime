//// The pads of the hidden caves as the content load makes them
//// (genesis_prime/unit/movement/pad): a type of data, so a connection can hold it.

import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import gleam/dict.{type Dict}

/// Where each pad's spawn puts a player who steps on it.
pub type Pads {
  Pads(by_spawn: Dict(SpawnId, Place))
}
