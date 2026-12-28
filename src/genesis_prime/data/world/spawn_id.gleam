//// The key of one spawn: the id of its row in the spawn table, which the world's import
//// keeps when it runs again, and which the map names when it has a creature started
//// there (genesis_prime/shared/creature/spawn). A spawn a development command makes for one
//// run of a map has a negative id (genesis_prime/platform/address/spawn_source); one the
//// server places for a quest objective has an id fixed by the client's tables alone, from
//// 1,000,000,000 up, which no stored row may have (genesis_prime/map/objective_spawn).

import gleam/bool
import gleam/int
import gleam/order
import gleam/set.{type Set}

/// One spawn, by its id.
pub type SpawnId {
  SpawnId(Int)
}

/// Spawns by their ids, lowest first.
pub fn compare(first: SpawnId, second: SpawnId) -> order.Order {
  let SpawnId(first) = first
  let SpawnId(second) = second
  int.compare(first, second)
}

/// The id of the first spawn the server places for a quest, 1,000,000,000: a placed
/// spawn's id is this plus its rank (genesis_prime/map/objective_spawn `rank_space`), above every id a
/// stored row is allowed (`objective_spawn.refusals`) and inside the 32-bit integer of the spawn
/// table's id and of a quest's used spawns (migrations 0008 and 0052). A spawn a run alone makes has a
/// negative id (genesis_prime/platform/address/spawn_source).
pub const first_placed_id = 1_000_000_000

/// Whether the spawn is one the server placed for a quest: its id is at or above `first_placed_id`. A
/// stored row never is one.
pub fn is_placed(id id: SpawnId) -> Bool {
  let SpawnId(number) = id
  number >= first_placed_id
}

/// The ids of the spawns the content load found: every row of the spawn table, started or
/// not, and every spawn the server placed for a quest objective, with the path missions whose
/// beacon one of them is.
pub type LoadedSpawns {
  LoadedSpawns(ids: Set(SpawnId), beaconed: Set(Int))
}

/// What a spawn id is to the loaded world.
pub type Presence {
  /// A spawn the load found.
  Loaded
  /// A spawn the load does not hold: a row that was deleted, or a placed spawn a stored row
  /// now serves.
  Lost
}

/// What the spawn is to the loaded spawns.
pub fn presence(spawns spawns: LoadedSpawns, spawn spawn: SpawnId) -> Presence {
  use <- bool.guard(when: set.contains(spawns.ids, spawn), return: Loaded)
  Lost
}
