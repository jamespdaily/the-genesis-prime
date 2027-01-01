//// What the tests of the content tables share: a connection to a database of the
//// test's own, and the fixture of the world database.

import data/world/terrain_support
import genesis_prime
import genesis_prime/character/quest/place_goal_marker
import genesis_prime/character/quest/place_objective.{type StoredPlace}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon_rows
import genesis_prime/data/world/target_group
import genesis_prime/platform/migration
import genesis_prime/platform/readiness
import genesis_prime/root/content/boss_ability as content_boss_ability
import genesis_prime/root/content/content
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/place_goal_marker as content_place_goal_marker
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/dict.{type Dict}
import gleam/erlang/process
import gleam/function
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string
import pog
import root/ask_support
import support/character_tables
import support/database_support
import support/dungeon_content
import support/event_wait
import support/language_file_support
import support/owned_key
import tools/dev_database
import tools/import_world_data
import tools/open_wait

/// The folder that holds the planted file of the world database
/// (`test/fixture/world_data/spawn.tsv`): the header and the 27 rows of the
/// Virtual Battle Beasts, 29113 to 29139.
pub const fixture_folder = "test/fixture/world_data"

/// A one-connection pool on the database, ready for its first query: a pool
/// opens its connection after it starts, so a first query is asked again while
/// none is open.
pub fn connect(database database: String) -> pog.Connection {
  connect_with(config: database_support.config(
    database_support.settings(),
    database:,
    pool_name: process.new_name("content_test_pool"),
    pool_size: 1,
  ))
}

/// A pool of this configuration, ready for its first query.
pub fn connect_with(config config: pog.Config) -> pog.Connection {
  start_pool(config:).1
}

/// A pool of this configuration, ready for its first query, with its process, which is linked
/// to the caller, so a test that ends the pool itself unlinks it first.
pub fn start_pool(config config: pog.Config) -> #(process.Pid, pog.Connection) {
  let assert Ok(started) = pog.start(config) as "the pool started"
  event_wait.until("the pool has a connection", fn() {
    result.is_ok(pog.query("select 1") |> pog.execute(started.data))
  })
  #(started.pid, started.data)
}

/// Every row of the spawn table of the database, read by the load's own page queries
/// (`content_spawn.rows`) on one checkout that lasts as long as the test does. A query on its own
/// is given pgo's 5,000 ms counted from the start of its checkout, so the wait for the connection
/// is in it, and a generated query takes no timeout of its own. The test's own deadline
/// (`owned_test.run`) is the limit that applies, as for `database_support.execute`.
pub fn stored_spawns(database database: String) -> List(Row) {
  let assert Ok(rows) =
    dev_database.transaction(
      db: connect(database:),
      deadline_ms: ask_support.beyond_the_test_ms,
      work: content_spawn.rows,
    )
    as "the stored spawn rows read back"
  rows
}

/// The places stored for quest goals as the load takes them from a migrated database of the
/// caller's own, checked over `tables`.
pub fn stored_goal_places(
  tables tables: table_store.Tables,
) -> Dict(Int, List(StoredPlace)) {
  stored_goal_places_in(
    database: database_support.new_database(on: database_support.shared()),
    tables:,
  )
}

/// The places stored for quest goals in the database, as `stored_goal_places` gives them.
pub fn stored_goal_places_in(
  database database: String,
  tables tables: table_store.Tables,
) -> Dict(Int, List(StoredPlace)) {
  let assert Ok(rows) = content_place_goal_marker.rows(connect(database:))
    as "the stored places read"
  let assert Ok(stored) =
    place_goal_marker.select(
      rows:,
      tables:,
      exit_goals: set.new(),
      elsewhere: set.new(),
    )
    as "the load takes every stored place"
  stored
}

/// A unit for each of the world's stored spawns the server starts, by its Creature2 row and
/// its faction.
pub fn units_of_world(
  rows rows: List(Row),
  tables tables: table_store.Tables,
  world_id world_id: Int,
) -> List(target_group.Unit) {
  list.filter(rows, fn(row) {
    row.world_id == world_id
    && spawn.starts_entity_type(entity_type: row.entity_type)
  })
  |> list.map(fn(row) {
    let assert Ok(creature) =
      creature2.get(tables:, id: id.Creature2Id(row.creature_id))
      as int.to_string(row.creature_id)
    target_group.Unit(
      creature_id: id.Creature2Id(row.creature_id),
      faction_id: id.Faction2Id(row.faction_id),
      unit_race_id: creature2.unit_race_id(creature),
      set_id: 0,
    )
  })
}

/// The result of one query of the test's own on the database, as text rows of
/// `psql -At`, trimmed.
pub fn psql(database database: String, sql sql: String) -> String {
  let assert Ok(output) =
    database_support.psql(
      with: database_support.settings(),
      database:,
      arguments: ["-At", "-c", sql],
    )
    as "the query ran"
  string.trim(output)
}

/// The number a column of `psql` holds, as Postgres writes it.
pub fn number(text: String) -> Float {
  let assert Ok(value) = import_world_data.number(text)
    as { "a number as Postgres writes it: " <> text }
  value
}

/// The count a `select count(*)` gives.
pub fn count(database database: String, sql sql: String) -> Int {
  let assert Ok(number) = int.parse(psql(database:, sql:))
    as "the query gave a number"
  number
}

/// How the load asks in these tests: the database is up, so an attempt is
/// answered, and none ends by a time of its own (`ask_support.beyond_the_test_ms`),
/// so the test's own deadline warns of an attempt never answered. 50 ms between
/// attempts.
pub fn asking() -> readiness.Settings {
  readiness.Settings(
    within_ms: ask_support.beyond_the_test_ms,
    attempt_ms: ask_support.beyond_the_test_ms,
    pause_ms: 50,
  )
}

/// The load of the committed content tables and the repository's migrations from the
/// database, under a key of its own.
pub fn load(
  database database: String,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  load_asking(database:, ask: asking(), probe: content.pool_probe)
}

/// `load` under the caller's key of a database that also has place files in, whose names
/// and texts `migrations` holds beside the repository's migrations.
pub fn load_recorded(
  database database: String,
  migrations migrations: List(migration.Migration),
  key key: table_store.Key,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  load_with(
    database:,
    key:,
    migrations:,
    ask: asking(),
    probe: content.pool_probe,
    terrain: terrain_support.flat_reader(),
    tables: character_tables.content_tables(),
    language_file: Texts([]),
    pool_settings: function.identity,
  )
}

/// The load with the way it asks the pool chosen by the test, over flat ground for every
/// square a spawn stands in.
pub fn load_asking(
  database database: String,
  ask ask: readiness.Settings,
  probe probe: fn(pog.Connection) -> readiness.Probe,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  load_with(
    database:,
    key: owned_key.new_fixture_key(),
    migrations: genesis_prime.load_migrations(),
    ask:,
    probe:,
    terrain: terrain_support.flat_reader(),
    tables: character_tables.content_tables(),
    language_file: Texts([]),
    pool_settings: function.identity,
  )
}

/// The load with the ground read by the test's own reader.
pub fn load_terrain(
  database database: String,
  terrain terrain: content_terrain.Reader,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  load_with(
    database:,
    key: owned_key.new_fixture_key(),
    migrations: genesis_prime.load_migrations(),
    ask: asking(),
    probe: content.pool_probe,
    terrain:,
    tables: character_tables.content_tables(),
    language_file: Texts([]),
    pool_settings: function.identity,
  )
}

/// The load over these tables of the test's own, which a caller built on its heap and never stored
/// (`character_tables.content_over`), as the server's start loads over the content tables it
/// read: the load over the shared, stored content tables cannot show what the load holds of them.
pub fn load_over(
  database database: String,
  tables tables: table_store.Tables,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  load_with(
    database:,
    key: owned_key.new_fixture_key(),
    migrations: genesis_prime.load_migrations(),
    ask: asking(),
    probe: content.pool_probe,
    terrain: terrain_support.flat_reader(),
    tables:,
    language_file: Texts([]),
    pool_settings: function.identity,
  )
}

/// The load with these creature names, each by its Creature2 id: the text the species word is
/// read from, which the client's text file gives the server's start. The test's language file
/// holds each name under the text id the creature's Creature2 row gives.
pub fn load_named(
  database database: String,
  names names: List(#(Int, String)),
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  let tables = character_tables.content_tables()
  let texts =
    list.map(names, fn(entry) {
      let assert Ok(creature) =
        creature2.get(tables:, id: id.Creature2Id(entry.0))
        as "the named creature has a Creature2 row"
      #(creature.localized_text_id_name, entry.1)
    })
  load_with(
    database:,
    key: owned_key.new_fixture_key(),
    migrations: genesis_prime.load_migrations(),
    ask: asking(),
    probe: content.pool_probe,
    terrain: terrain_support.flat_reader(),
    tables:,
    language_file: Texts(texts),
    pool_settings: function.identity,
  )
}

/// The load with the language file at this path, which a test plants, misses or spoils.
pub fn load_language(
  database database: String,
  language_file language_file: String,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  load_with(
    database:,
    key: owned_key.new_fixture_key(),
    migrations: genesis_prime.load_migrations(),
    ask: asking(),
    probe: content.pool_probe,
    terrain: terrain_support.flat_reader(),
    tables: character_tables.content_tables(),
    language_file: Path(language_file),
    pool_settings: function.identity,
  )
}

/// A connection of a pool held by a transaction of another process, until `release` gets a
/// message; `ended` gets one when the transaction has ended.
pub type Held {
  Held(release: process.Subject(Nil), ended: process.Subject(Nil))
}

/// Holds one connection of `db` in a transaction that runs `under` on it, and returns once `under`
/// has run. The transaction's checkout lasts as long as the test does (`dev_database.transaction`;
/// `pog.transaction`'s is dropped after 5,000 ms). The holder makes the subject it waits on and
/// hands it over, because a subject's messages go to the process that made it.
pub fn hold(
  db db: pog.Connection,
  under under: fn(pog.Connection) -> Nil,
) -> Held {
  let ready = process.new_subject()
  let ended = process.new_subject()
  let _holder =
    process.spawn(fn() {
      let assert Ok(Nil) =
        dev_database.transaction(
          db:,
          deadline_ms: ask_support.beyond_the_test_ms,
          work: fn(connection) {
            under(connection)
            let release = process.new_subject()
            process.send(ready, release)
            Ok(open_wait.received(
              from: release,
              what: "the test to let the held connection go",
            ))
          },
        )
        as "the transaction that holds the connection ended"
      process.send(ended, Nil)
    })
  let release =
    open_wait.received(from: ready, what: "the connection to be held")
  Held(release:, ended:)
}

/// Lets go of a held connection and returns once its transaction has ended.
pub fn let_go(held held: Held) -> Nil {
  process.send(held.release, Nil)
  open_wait.received(from: held.ended, what: "the held connection to end")
}

/// The load over the database while another connection holds `table` locked, with the load's
/// own pool waiting at most 1 ms for a lock (Postgres's `lock_timeout`), so the first query that
/// reads the table fails after about 1 ms, whatever the machine's speed, and a query of another
/// table is not delayed. The lock is let go when the load has answered.
pub fn load_while_locked(
  database database: String,
  table table: String,
) -> Result(Nil, content.LoadError) {
  let held =
    hold(db: connect(database:), under: fn(connection) {
      let assert Ok(_) =
        pog.query("lock table " <> table <> " in access exclusive mode")
        |> pog.execute(connection)
        as "the table was locked"
      Nil
    })
  let #(loaded, _key) =
    load_with(
      database:,
      key: owned_key.new_fixture_key(),
      migrations: genesis_prime.load_migrations(),
      ask: asking(),
      probe: content.pool_probe,
      terrain: terrain_support.flat_reader(),
      tables: character_tables.content_tables(),
      language_file: Texts([]),
      pool_settings: pog.connection_parameter(_, "lock_timeout", "1"),
    )
  let_go(held)
  loaded
}

/// The language file a load reads: one planted from these texts by text id, or one at a path.
type Language {
  Texts(List(#(Int, String)))
  Path(String)
}

fn load_with(
  database database: String,
  key key: table_store.Key,
  migrations migrations: List(migration.Migration),
  ask ask: readiness.Settings,
  probe probe: fn(pog.Connection) -> readiness.Probe,
  terrain terrain: content_terrain.Reader,
  tables tables: table_store.Tables,
  language_file language_file: Language,
  pool_settings pool_settings: fn(pog.Config) -> pog.Config,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  let pool =
    database_support.config(
      database_support.settings(),
      database:,
      pool_name: process.new_name("content_load_pool"),
      pool_size: 1,
    )
    |> pool_settings
  let load = fn(file) {
    content.load(
      tables:,
      migrations:,
      pool:,
      ask:,
      probe:,
      terrain:,
      language_file: file,
      key:,
    )
  }
  #(
    case language_file {
      Path(file) -> load(file)
      Texts(texts) -> language_file_support.with_texts(texts:, body: load)
    },
    key,
  )
}

/// The content terms the key holds, each as its table's name and its id, in order.
@external(erlang, "content_support_ffi", "terms")
pub fn terms(key: table_store.Key) -> List(#(String, Int))

/// Runs `sql` on the database as the test's administrator.
pub fn change(database database: String, sql sql: String) -> Nil {
  let assert Ok(_) =
    database_support.psql(
      with: database_support.settings(),
      database:,
      arguments: ["-c", sql],
    )
    as "the change to the database ran"
  Nil
}

/// The SQL text that reads the id of the creature's one drop list, for a statement that names a
/// list (`creature_drop.list_id`). A migrated database holds lists of its own (the Coldburrow
/// Xenobreeder's), so the list a test inserts does not take id 1; a creature with two lists
/// fails the statement.
pub fn list_of(creature creature: Int) -> String {
  "(select id from creature_drop_list where creature_id = "
  <> int.to_string(creature)
  <> ")"
}

/// The creatures whose drop lists `priv/migrations/0183_quest_start_drops.sql` and
/// `0188_skeech_hag_drops.sql` write by hand, as the items of an SQL list.
pub const start_drop_creatures =
  "21534, 24878, 30321, 35991, 39644, 25989, 27358, 26620"

/// Removes the drop lists of `start_drop_creatures`, which a migrated database holds, so that
/// the lists a test reads or counts are its own.
pub fn without_the_start_drop_lists(database database: String) -> Nil {
  change(
    database:,
    sql: "delete from creature_drop where list_id in (select id from creature_drop_list where creature_id in ("
      <> start_drop_creatures
      <> "));
delete from creature_drop_list where creature_id in ("
      <> start_drop_creatures
      <> ");",
  )
}

/// The text Postgres refused the statement with, or fails the test when it ran.
pub fn refused(
  database database: String,
  statement statement: String,
) -> String {
  let assert Error(database_support.CommandFailed(output:)) =
    database_support.psql(
      with: database_support.settings(),
      database:,
      arguments: ["-c", statement],
    )
    as { "the statement was refused: " <> statement }
  output
}

/// The QuestObjective ids the migrated database holds in the table (`objective_set.tables`),
/// read from a database of the test's own.
pub fn objective_ids(table table: String) -> Set(Int) {
  let database = database_support.new_database(on: database_support.shared())
  objective_ids_in(database:, table:)
}

/// The QuestObjective ids the database holds in the table, as `objective_ids` reads them.
pub fn objective_ids_in(
  database database: String,
  table table: String,
) -> Set(Int) {
  let assert Ok(rows) = objective_set.rows(db: connect(database:))
    as "the query ran"
  set.from_list(objective_set.ids(rows:, table:))
}

/// A SHA-256 for a planted import record of the spawn file.
pub const planted_sha =
  "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

/// Another SHA-256, for an import that changed.
pub const changed_sha =
  "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"

/// Records an import of the spawn file of 77,794 rows with this digest in the database's
/// `content_import`, replacing the record that is there.
pub fn plant_import(database database: String, sha256 sha256: String) -> Nil {
  change(
    database:,
    sql: "insert into content_import (file, sha256, rows, imported_at) values ('spawn.tsv', '"
      <> sha256
      <> "', 77794, now()) on conflict (file) do update set sha256 = excluded.sha256",
  )
}

/// The creature count of one of the load's report lines, which ends `: creatures N, spawns M`.
pub fn creatures_counted_in(line line: String) -> Int {
  let assert Ok(#(_, counted)) = string.split_once(line, ": creatures ")
    as { "the line counts creatures: " <> line }
  let assert Ok(#(creatures, _)) = string.split_once(counted, ",")
    as { "the count has creatures and spawns: " <> line }
  let assert Ok(count) = int.parse(creatures)
    as { "the creatures are a number: " <> line }
  count
}

/// The records of the database's dungeon rows, read as the content load reads them.
pub fn dungeon_records(
  database database: String,
  tables tables: table_store.Tables,
) -> dungeon_rows.Selected {
  let assert Ok(records) = content_dungeon.load(db: connect(database:), tables:)
    as "the stored dungeon rows load"
  records
}

/// The rows of the database's boss_ability table, read as the load reads them.
pub fn boss_ability_rows(database database: String) -> List(boss_ability.Row) {
  let assert Ok(rows) = content_boss_ability.rows(db: connect(database:))
    as "the query ran"
  rows
}

/// The whole numbers a query of one column gives, in the query's order.
pub fn ids(database database: String, sql sql: String) -> List(Int) {
  psql(database:, sql:)
  |> string.split("\n")
  |> list.filter_map(int.parse)
}

/// The worlds of the six built places, those of `dungeon_content.records`.
pub fn six_places() -> List(Int) {
  list.map(dungeon_content.records().dungeons, fn(record) { record.world_id })
}

/// The worlds of the database's dungeons beyond `six_places`: the places added after them,
/// whose rows a count made for the six does not take in.
pub fn later_places(database database: String) -> List(Int) {
  let six = six_places()
  ids(database:, sql: "select world_id from dungeon order by world_id")
  |> list.filter(fn(world_id) { !list.contains(six, world_id) })
}

/// The SQL condition on a `world_id` column that holds for a row of a later place
/// (`later_places`), and for no row where there is none.
pub fn in_later_places(database database: String) -> String {
  "world_id = any('{"
  <> string.join(list.map(later_places(database:), int.to_string), ",")
  <> "}'::integer[])"
}

/// Deletes the spawns of the later places (`later_places`), so that a test counts over the
/// spawns it counted before they were added.
pub fn empty_later_places(database database: String) -> Nil {
  change(
    database:,
    sql: "delete from spawn where " <> in_later_places(database:),
  )
}

/// `tables` holding the dungeons of the database's dungeon rows.
pub fn with_stored_dungeons(
  database database: String,
  tables tables: table_store.Tables,
) -> table_store.Tables {
  let key = owned_key.new_fixture_key()
  content_dungeon.put(key:, selected: dungeon_records(database:, tables:))
  table_store.with_content(tables:, key:)
}
