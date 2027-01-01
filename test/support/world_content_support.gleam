//// The content a replay of a recorded sitting loads: the world database's
//// spawn file imported into a database of its own, the server's own content
//// load over the client's whole tables and the real ground, run once for the
//// whole test run and shared by every test and every replay that reads it.
////
//// ```
//// GENESIS_WORLD_DATA ─▶ import_world_data.import_spawns ─▶ a new database
//// GENESIS_TERRAIN_DIR ─▶ content.load(every_table, the repository's migrations) ─▶ key + manifest
//// ```
////
//// A test that reads it carries `unitest.tag("world_data")` and a guard on both
//// variables; the load refuses on any row the live server's start would refuse.

import data/world/terrain_support
import envoy
import genesis_prime
import genesis_prime/character/quest/kill_objective
import genesis_prime/data/content/manifest.{type Manifest}
import genesis_prime/data/table/id.{type Creature2Id, Creature2Id}
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/platform/digest
import genesis_prime/root/content/content
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/spawn
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{Some}
import gleam/set.{type Set}
import shared/creature/spawn_support
import simplifile
import support/client_tables
import support/content_support
import support/database_support
import support/literal_area
import support/owned_key
import tools/import_world_data
import tools/owned_test

/// The SHA-256 of the `spawn.tsv` the tests that pin the real world database's terms
/// were written against.
pub const pinned_spawn_sha256 =
  "e343e8f9966072cf0147fe738cb19e2ebc9987440e9f8325babda3133ddef002"

/// The content a load put under `key`, with the manifest it recorded, the database the world
/// database's spawn file was imported into, which holds the rows as the world database records them,
/// and the bytes the load's terms took (`literal_area.growth`).
pub type WorldContent {
  WorldContent(key: Key, manifest: Manifest, database: String, room: Int)
}

/// Whether both folders the load reads are there: the world database is named, and the
/// ground is at its folder (`terrain_support.real_folder`) with the client's tables.
pub fn present() -> Bool {
  envoy.get("GENESIS_WORLD_DATA") != Error(Nil)
  && terrain_support.real_folder_present()
}

/// The SHA-256 of the `spawn.tsv` in the world database folder.
pub fn spawn_file_sha256() -> String {
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw GENESIS_WORLD_DATA"
  let assert Ok(bytes) = simplifile.read_bits(folder <> "/spawn.tsv")
    as "spawn.tsv reads"
  digest.sha256(bytes)
}

/// The world content: loaded on the first call of the run, and the same one for every
/// later call, in any test process.
pub fn world_content() -> WorldContent {
  database_support.once("world_content", load)
}

/// The stored spawn rows of the world database, read back once for the run from the database
/// the world content imported them into.
pub fn stored_rows() -> List(spawn.Row) {
  let database = world_content().database
  database_support.once("world_content_stored_rows", fn() {
    content_support.stored_spawns(database:)
  })
}

/// The creatures the migrations' vendor rows make sell, read once for the run from the database
/// the world content imported its rows into.
fn vendor_creatures() -> Set(Creature2Id) {
  let database = world_content().database
  database_support.once("world_content_vendor_creatures", fn() {
    let assert Ok(rows) =
      content_vendor.vendor_rows(content_support.connect(database:))
      as "the vendor rows read"
    set.from_list(list.map(rows, fn(row) { Creature2Id(row.creature_id) }))
  })
}

/// The selection over these stored rows with the client's tables, the kill objectives and the
/// stored vendors, the boss given faction 233: the spawns the load keeps and the left-out counts
/// it logs.
pub fn selected(
  tables tables: store.Tables,
  rows rows: List(spawn.Row),
) -> spawn.Selection {
  spawn.select(
    kills: content_support.objective_ids(table: kill_objective.table),
    rows:,
    tables:,
    formulas: rating.formulas(tables:),
    kinds: spawn_support.kinds(),
    vendor_creatures: vendor_creatures(),
    factions: spawn_support.the_boss_is_given_233(tables:),
  )
}

/// The selection over the world database's stored rows (`stored_rows`), taken once for the run.
pub fn selection() -> spawn.Selection {
  let rows = stored_rows()
  database_support.once("world_content_selection", fn() {
    selected(tables: client_tables.with_content_tables(), rows:)
  })
}

fn load() -> WorldContent {
  let started = owned_test.monotonic_milliseconds()
  let database = imported_database()
  io.println(
    "world content: the import "
    <> int.to_string(owned_test.monotonic_milliseconds() - started)
    <> " ms",
  )
  world_content_over(database:)
}

/// A database of its own, not shared, with the world database's spawn file imported and the
/// spawns of the later places deleted (`content_support.empty_later_places`): a test counts
/// over the six places and the open worlds.
pub fn imported_database() -> String {
  let database =
    with_world_database(
      database_support.new_database(on: database_support.shared()),
    )
  content_support.empty_later_places(database:)
  database
}

/// The database, with the spawns of the world database imported into it.
pub fn with_world_database(database database: String) -> String {
  let assert Ok(world_data) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw GENESIS_WORLD_DATA"
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder: world_data,
    )
    as "the world database imports"
  database
}

/// The content of the server's load over this database, which holds the world database's spawn
/// rows. The load only reads the database, so it may be one that other tests share.
pub fn world_content_over(database database: String) -> WorldContent {
  let terrain = terrain_support.real_folder()
  // The client's tables are built on the first call of the run (`database_support.once`), minutes
  // on a slow machine, and are no part of the load, so their time is its own. It
  // is the time this test waited: another test may have built them already (0 ms) or be building
  // them now, and the build says its own time when it ends (`database_support_ffi:create/2`).
  let build_started = owned_test.monotonic_milliseconds()
  let tables = client_tables.every_table()
  let started = owned_test.monotonic_milliseconds()
  let key = owned_key.new_shared_key()
  let pool =
    database_support.config(
      database_support.settings(),
      database:,
      pool_name: process.new_name("world_content_pool"),
      pool_size: 1,
    )
  let #(loaded, room) =
    client_tables.with_language_file(fn(file) {
      use <- literal_area.growth
      content.load(
        tables:,
        migrations: genesis_prime.load_migrations(),
        pool:,
        ask: content_support.asking(),
        probe: content.pool_probe,
        terrain: content_terrain.folder_reader(terrain),
        language_file: file,
        key:,
      )
    })
  let loaded_at = owned_test.monotonic_milliseconds()
  io.println(
    "world content: waited "
    <> int.to_string(started - build_started)
    <> " ms for the client's tables, the load "
    <> int.to_string(loaded_at - started)
    <> " ms",
  )
  let assert Ok(Nil) = loaded
    as "the real world database loads over the client's whole tables and the real ground"
  let assert Some(manifest) = manifest.of(key)
    as "the load recorded a manifest of the spawn file it read"
  WorldContent(key:, manifest:, database:, room:)
}
