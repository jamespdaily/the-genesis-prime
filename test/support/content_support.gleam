//// What the tests of the content tables share: a connection to a database of the
//// test's own, and the fixture of the world database.

import data/world/terrain_support
import genesis_prime
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/readiness
import genesis_prime/root/content/content
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/spawn.{type Row}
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
import support/event_wait
import support/language_file_support
import support/owned_key
import tools/dev_database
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
  let assert Ok(started) = pog.start(config) as "the pool started"
  event_wait.until("the pool has a connection", fn() {
    result.is_ok(pog.query("select 1") |> pog.execute(started.data))
  })
  started.data
}

/// Every row of the spawn table of the database, read by the load's own query
/// (`content_spawn.rows`) on a checkout that lasts as long as the test does.
/// A query on its own is dropped after pgo's 5,000 ms for a checkout, the whole
/// read included. The read of the whole world database (77,794 rows) takes 63
/// to 96 ms in Postgres and 0.5 to 0.7 s on a Mac, also with four reads at once,
/// most of it the pool's and pog's decoding on the BEAM's schedulers. CI's
/// world-data part, which imports the same file and reads it in four tests at
/// once, took 154 to 268 s where a Mac takes 12 s, 13 to 22 times as long, which
/// puts the read past 5,000 ms (`query_timeout`). The test's own deadline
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

/// The load with the way it asks the pool chosen by the test, over flat ground for every
/// square a spawn stands in.
pub fn load_asking(
  database database: String,
  ask ask: readiness.Settings,
  probe probe: fn(pog.Connection) -> readiness.Probe,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  load_with(
    database:,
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
    ask: asking(),
    probe: content.pool_probe,
    terrain: terrain_support.flat_reader(),
    tables: character_tables.content_tables(),
    language_file: Path(language_file),
    pool_settings: function.identity,
  )
}

/// The load over the database while another connection holds `table` locked, with the load's
/// own pool waiting at most 1 ms for a lock (Postgres's `lock_timeout`), so the first query that
/// reads the table fails after about 1 ms, whatever the machine's speed, and a query of another
/// table is not delayed. The lock is let go when the load has answered.
pub fn load_while_locked(
  database database: String,
  table table: String,
) -> Result(Nil, content.LoadError) {
  let holder_pool = connect(database:)
  let locked = process.new_subject()
  let ended = process.new_subject()
  let _holder =
    process.spawn(fn() {
      let assert Ok(Nil) =
        dev_database.transaction(
          db: holder_pool,
          deadline_ms: ask_support.beyond_the_test_ms,
          work: fn(connection) {
            let assert Ok(_) =
              pog.query("lock table " <> table <> " in access exclusive mode")
              |> pog.execute(connection)
              as "the table was locked"
            // A subject's messages go to the process that made it, so the holder makes the one
            // it waits on and hands it over.
            let release = process.new_subject()
            process.send(locked, release)
            Ok(open_wait.received(
              from: release,
              what: "the load to answer, so the lock is let go",
            ))
          },
        )
        as "the lock's transaction ended"
      process.send(ended, Nil)
    })
  let release = open_wait.received(from: locked, what: "the table to be locked")
  let #(loaded, _key) =
    load_with(
      database:,
      ask: asking(),
      probe: content.pool_probe,
      terrain: terrain_support.flat_reader(),
      tables: character_tables.content_tables(),
      language_file: Texts([]),
      pool_settings: pog.connection_parameter(_, "lock_timeout", "1"),
    )
  process.send(release, Nil)
  open_wait.received(from: ended, what: "the lock to be let go")
  loaded
}

/// The language file a load reads: one planted from these texts by text id, or one at a path.
type Language {
  Texts(List(#(Int, String)))
  Path(String)
}

fn load_with(
  database database: String,
  ask ask: readiness.Settings,
  probe probe: fn(pog.Connection) -> readiness.Probe,
  terrain terrain: content_terrain.Reader,
  tables tables: table_store.Tables,
  language_file language_file: Language,
  pool_settings pool_settings: fn(pog.Config) -> pog.Config,
) -> #(Result(Nil, content.LoadError), table_store.Key) {
  let key = owned_key.new_fixture_key()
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
      migrations: genesis_prime.load_migrations(),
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
