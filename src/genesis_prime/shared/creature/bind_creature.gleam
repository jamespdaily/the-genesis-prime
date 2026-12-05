//// The creatures that bind a player: a stub that finds none.

import genesis_prime/data/table/loader/store
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/spawn
import gleam/dict.{type Dict}

/// A creature of the Creature2 table whose bindPointId names a bind point, with the
/// creature's own description for the coverage run's lines.
pub type Terminal {
  Terminal(creature_id: Int, bind_point_id: Int, name: String)
}

/// The bind creatures split by whether the spawn table holds a row of entity type 19 for
/// them: the ones the server spawns and the ones with no spawn.
pub type Listing {
  Listing(spawned: List(Terminal), without_spawn: List(Terminal))
}

/// Every bind creature of the tables: not read yet.
pub fn terminals(tables _tables: store.Tables) -> List(Terminal) {
  []
}

/// The bind creatures split by these spawn rows: not read yet.
pub fn listed(
  tables _tables: store.Tables,
  rows _rows: List(spawn.Row),
) -> Listing {
  Listing(spawned: [], without_spawn: [])
}

/// The place of each bind point, keyed by BindPoint id, from its creature's spawn row: not
/// read yet.
pub fn places(
  tables _tables: store.Tables,
  rows _rows: List(spawn.Row),
) -> Dict(Int, start_place.Place) {
  dict.new()
}

/// The lines the coverage run prints for the bind creatures: not written yet.
pub fn report(listing _listing: Listing) -> List(String) {
  []
}

/// The BindPoint row of each bind creature: not required yet.
pub fn requirements() -> List(store.Requirement) {
  []
}
