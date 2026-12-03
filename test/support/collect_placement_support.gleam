//// What the tests of the placement (`genesis_prime/map/objective_spawn`) share: a stored row of a
//// creature, and the placement the content load makes over the fixture's tables with one stored
//// row of a creature no objective names in each world a test holds spawns for.

import envoy
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/objective_spawn.{type Placed}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/set
import shared/creature/spawn_support
import support/content_support
import support/database_support
import support/place_support
import tools/import_world_data

/// A creature that no objective names (Creature2 4064), which a test stores in a world so that
/// the world is one the server holds spawns for.
pub const filler = 4064

/// A row of the creature `creature_id` that a spawn table could hold, with the id and in the
/// world given: what the load's own builder makes of the creature's Creature2 row, used here
/// only as a stored input.
pub fn stored(
  tables tables: store.Tables,
  id id: Int,
  creature_id creature_id: Int,
  world_id world_id: Int,
) -> Row {
  let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
    as "the fixture holds the creature"
  spawn.creature_row(
    looks: spawn.looks(tables:),
    id: SpawnId(id),
    creature:,
    place: place_support.at(
      world_id:,
      world_zone_id: 5968,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    ),
    level: None,
    factions: creature_faction.none(),
  )
}

/// One stored row of the filler in each of the worlds, ids from 1.
pub fn holding_spawns_in(
  tables tables: store.Tables,
  worlds worlds: List(Int),
) -> List(Row) {
  list.index_map(worlds, fn(world_id, index) {
    stored(tables:, id: index + 1, creature_id: filler, world_id:)
  })
}

/// The placement the content load makes over the tables when `stored` are the stored rows:
/// the kinds migration 0029 leaves, no chosen faction, and no objective in the kill or click
/// table.
pub fn placed_over(
  tables tables: store.Tables,
  stored stored: List(Row),
) -> Placed {
  objective_spawn.place(
    tables:,
    stored:,
    factions: creature_faction.none(),
    kinds: spawn_support.turret_kinds(),
    kills: set.new(),
    clicks: set.new(),
    grounds: dict.new(),
  )
}

/// The placement over the tables with the filler stored in each of the worlds.
pub fn placed_in(
  tables tables: store.Tables,
  worlds worlds: List(Int),
) -> Placed {
  placed_over(tables:, stored: holding_spawns_in(tables:, worlds:))
}

/// The id of the one click row placed of this creature, with the filler stored in each of the
/// worlds: the object a player uses. Stops the test when the placement made none or several.
pub fn placed_id_of(
  tables tables: store.Tables,
  creature creature: Int,
  worlds worlds: List(Int),
) -> Int {
  let placed = placed_in(tables:, worlds:)
  let assert [row] =
    list.filter(placed.click_rows, fn(row: Row) { row.creature_id == creature })
    as "the placement stands the creature once"
  let SpawnId(number) = row.id
  number
}

/// The rows of the world database, imported into a database of the test's own and read back
/// (with the migrations' seeded rows). A test that calls it holds the `world_data` tag and a
/// guard on `GENESIS_WORLD_DATA`.
pub fn stored_by_the_world_database() -> List(Row) {
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  content_support.stored_spawns(database:)
}
