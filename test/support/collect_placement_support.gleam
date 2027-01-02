//// What the tests of the placement (`genesis_prime/map/objective_spawn`) share: a stored row of a
//// creature, the placement the content load makes over the fixture's tables with one stored
//// row of a creature no objective names in each world a test holds spawns for, and the
//// placement over the place files and the world database.

import data/world/terrain_support
import envoy
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, WorldLocation2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/checklist_index.{type Candidate}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/objective_spawn.{type Placed}
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_set.{type Sets}
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{None}
import gleam/set
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import support/place_support
import support/world_content_support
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
  content_support.stored_spawns(
    database: world_content_support.imported_database(),
  )
}

/// The stored spawns the place files give the creatures, in a migrated database of the
/// caller's own.
pub fn stored_in_places(creatures creatures: List(Int)) -> List(Row) {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  content_support.stored_spawns(database:)
  |> list.filter(fn(row) { list.contains(creatures, row.creature_id) })
}

/// The number of a row's spawn id.
pub fn number_of(row row: Row) -> Int {
  let SpawnId(number) = row.id
  number
}

/// Whether two positions are within a millimetre.
pub fn close(left: Float, right: Float) -> Bool {
  float.absolute_value(left -. right) <. 0.001
}

/// The rows of the creature.
pub fn of_creature(rows rows: List(Row), creature creature: Int) -> List(Row) {
  list.filter(rows, fn(row) { row.creature_id == creature })
}

/// The rows placed as stands of the creature.
pub fn stood(placed placed: Placed, creature creature: Int) -> List(Row) {
  list.filter(placed.stand_rows, fn(row: Row) { row.creature_id == creature })
}

/// The circle the tables hold; stops the test when they hold none.
pub fn circle_of(
  tables tables: store.Tables,
  circle_id circle_id: Int,
) -> world_location2.WorldLocation2 {
  let assert Ok(circle) =
    world_location2.get(tables:, id: WorldLocation2Id(circle_id))
    as "the fixture holds the circle"
  circle
}

/// Whether the row is in the circle's world and within the circle's radius of its centre, in
/// (x, z).
pub fn inside(
  row row: Row,
  circle circle: world_location2.WorldLocation2,
) -> Bool {
  let dx = row.x -. circle.position0
  let dz = row.z -. circle.position2
  row.world_id == circle.world_id
  && dx *. dx +. dz *. dz <=. circle.radius *. circle.radius +. 0.000001
}

/// How far the row is from the circle's centre, in (x, z).
pub fn from_centre(
  row row: Row,
  circle circle: world_location2.WorldLocation2,
) -> Float {
  let dx = row.x -. circle.position0
  let dz = row.z -. circle.position2
  let assert Ok(distance) = float.square_root(dx *. dx +. dz *. dz)
  distance
}

/// The checklist units placed of the creature.
pub fn checklist_units(
  placed placed: Placed,
  creature creature: Int,
) -> List(Row) {
  list.filter(placed.checklist_rows, fn(row: Row) {
    row.creature_id == creature
  })
}

/// The spawns of the rows as the checklist index reads them (`spawn.checklist_candidate`).
pub fn candidates_of(
  tables tables: store.Tables,
  rows rows: List(Row),
  sets sets: Sets,
) -> List(Candidate) {
  list.map(rows, fn(row: Row) {
    let assert Ok(creature) =
      creature2.get(tables, Creature2Id(row.creature_id))
      as "the client holds the creature of every row"
    spawn.checklist_candidate(
      spawn_id: row.id,
      world_id: row.world_id,
      creature:,
      faction_id: row.faction_id,
      sets:,
    )
  })
}

/// The shortest distance across (x, z) between two of the rows, as an infinity when
/// fewer than two stand.
pub fn nearest_pair(rows rows: List(Row)) -> Float {
  list.fold(list.combination_pairs(rows), 1.0e30, fn(least, pair) {
    let #(one, other) = pair
    float.min(
      least,
      terrain_support.distance(across: one.x -. other.x, down: one.z -. other.z),
    )
  })
}

/// A database of its own with the place files and the world database, and what the placement
/// reads over it as the content load does.
pub type World {
  World(
    database: String,
    tables: store.Tables,
    factions: creature_faction.Factions,
    kills: set.Set(Int),
    clicks: set.Set(Int),
    stored: List(Row),
  )
}

/// The places and the world database in a new database (`GENESIS_WORLD_DATA`), over the
/// client's tables.
pub fn places_and_world_database() -> World {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the sweep saw GENESIS_WORLD_DATA"
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  let tables = client_tables.with_content_tables()
  let assert Ok(rows) =
    content_creature_faction.rows(db: content_support.connect(database:))
    as "the creature_faction rows read back"
  let assert Ok(factions) = creature_faction.select(rows:, tables:)
  World(
    database:,
    tables:,
    factions:,
    kills: content_support.objective_ids_in(
      database:,
      table: kill_objective.table,
    ),
    clicks: content_support.objective_ids_in(
      database:,
      table: click_objective.table,
    ),
    stored: content_support.stored_spawns(database:),
  )
}

/// What the placement stands beside these stored rows of the world.
pub fn placed_beside(world world: World, stored stored: List(Row)) -> Placed {
  objective_spawn.place(
    tables: world.tables,
    stored:,
    factions: world.factions,
    kinds: spawn_support.turret_kinds(),
    kills: world.kills,
    clicks: world.clicks,
    grounds: dict.new(),
  )
}
