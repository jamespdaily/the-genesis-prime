//// The script that applies the migration files and records them
//// (`scripts/data/apply_migrations.sh`), which `./check`, the tests' template database
//// and the play database all use. Expected values come from these places.
//// - The card's tests: each file is applied and recorded by name and hash; a
////   database made before the record has its first four migrations marked
////   applied once, and then starts.
//// - The hash is the SHA-256 of the file's bytes as lower-case hex, computed
////   here by `genesis_prime/platform/migration`, not by the script.
//// - A file and its record are one transaction (the script's own header): a
////   file that fails leaves neither.
//// - The four migrations that ran before the record existed are
////   `0001_account_and_character` to `0004_character_needs_rename`; their
////   files are unchanged by the record.
//// - The place files of `priv/places` (the script's header): a changed place is
////   replaced and an unchanged one skipped, every place goes in again after a
////   migration, a place with no file loses its rows, and all places go in in one
////   transaction, one run at a time. Their tests plant place files of their own,
////   which give creature ids no client row has a faction.

import genesis_prime
import genesis_prime/platform/digest
import genesis_prime/platform/migration.{type Migration, Migration, Recorded}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import pog
import simplifile
import support/content_support
import support/database_support.{type Shared}
import support/event_wait
import tools/open_wait
import tools/owned_test
import unitest

/// The migrations that ran on a database before the record existed.
const first_four = [
  "0001_account_and_character", "0002_character_list_columns",
  "0003_character_look", "0004_character_needs_rename",
]

/// What a database recorded: the rows of its schema_migration, by name.
fn recorded(shared: Shared, database: String) -> List(Migration) {
  let assert Ok(printed) =
    database_support.psql(with: shared.settings, database:, arguments: [
      "-At",
      "-c",
      "select name || '|' || sha256 from schema_migration order by name",
    ])
    as "the record reads"
  printed
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
  |> list.map(fn(line) {
    let assert [name, sha256] = string.split(line, "|")
      as "a row is a name and a hash"
    Migration(name:, sha256:)
  })
}

/// A database that has the four first migrations' tables and no record, as the
/// play database was before the record existed.
fn database_made_before_the_record(shared: Shared) -> String {
  let database = database_support.new_empty_database(on: shared, options: "")
  list.each(first_four, fn(name) {
    let assert Ok(_) =
      database_support.psql(with: shared.settings, database:, arguments: [
        "-f",
        "priv/migrations/" <> name <> ".sql",
      ])
      as "an old migration applied"
  })
  database
}

fn failed_output(
  result: Result(String, database_support.CommandFailed),
) -> String {
  let assert Error(database_support.CommandFailed(output:)) = result
    as "the script refused"
  output
}

pub fn a_migrated_database_has_each_file_recorded_with_its_name_and_hash_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  assert Recorded(recorded(shared, database)) == Recorded(files())
    as "the rows are the files: name and the SHA-256 of the bytes"
  assert migration.check(files: files(), recorded: Recorded(files())) == Ok(Nil)
}

fn files() -> List(Migration) {
  genesis_prime.load_migrations()
}

pub fn applying_again_applies_nothing_and_records_nothing_twice_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let before = recorded(shared, database)
  let assert Ok(printed) =
    database_support.migrate(with: shared.settings, database:, arguments: [
      database_support.without_places,
    ])
    as "applying to a migrated database succeeds"
  assert !string.contains(printed, "applying") as "no file was applied again"
  assert recorded(shared, database) == before
}

pub fn a_file_that_fails_is_neither_applied_nor_recorded_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  let output =
    failed_output(
      database_support.migrate_over(shared:, database:, extra: [
        #(
          "0001_fails.sql",
          "create table made_then_lost (a int);\nselect 1 / 0;\n",
        ),
      ]),
    )
  assert string.contains(output, "division by zero")
    as "the script stopped at the file that failed"
  assert list.map(recorded(shared, database), fn(row) { row.name })
    == ["0000_schema_migration"]
    as "the first file is applied and recorded, the failing one is not"
  assert database_support.printed(
      shared:,
      database:,
      query: "select to_regclass('made_then_lost') is null",
    )
    == "t"
    as "the failing file's first statement was rolled back with the rest"
}

pub fn migration_0014_refuses_a_database_that_is_not_utf8_and_leaves_it_at_0013_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database =
    database_support.new_empty_database(
      on: shared,
      options: "template template0 encoding 'LATIN1' locale_provider libc lc_collate 'C' lc_ctype 'C'",
    )
  let output =
    failed_output(
      database_support.migrate(with: shared.settings, database:, arguments: []),
    )
  assert string.contains(output, "migration 0014 needs a UTF8 database")
    as "the name check counts characters and matches letters as UTF-8, so the migration stops at its first statement"
  assert database_support.printed(
      shared:,
      database:,
      query: "select max(name) from schema_migration",
    )
    == "0013_character_health"
    as "the earlier files are applied and recorded, and 0014 is neither"
}

pub fn a_file_that_succeeds_whose_record_fails_leaves_nothing_behind_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  // The file makes a table and then a constraint that its own record breaks, so
  // the file runs to its end and the insert after it fails: the file and its
  // record are one transaction, or the table would stay.
  let output =
    failed_output(
      database_support.migrate_over(shared:, database:, extra: [
        #(
          "0001_effect.sql",
          "create table effect_left (a int);\nalter table schema_migration add constraint no_such_record check (name <> '0001_effect');\n",
        ),
      ]),
    )
  assert string.contains(output, "no_such_record")
    as "the insert of the record is what failed"
  assert list.map(recorded(shared, database), fn(row) { row.name })
    == ["0000_schema_migration"]
    as "only the first file is recorded"
  assert database_support.printed(
      shared:,
      database:,
      query: "select to_regclass('effect_left') is null",
    )
    == "t"
    as "the file's table was rolled back with its failed record"
  assert database_support.printed(
      shared:,
      database:,
      query: "select count(*) from pg_constraint where conname = 'no_such_record'",
    )
    == "0"
    as "and so was its constraint"
}

pub fn only_the_files_directly_in_the_folder_are_applied_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  let assert Ok(_) =
    database_support.migrate_over(shared:, database:, extra: [
      #("0001_real.sql", "create table real_one (a int);\n"),
      #("old/0002_in_a_subfolder.sql", "create table in_a_subfolder (a int);\n"),
    ])
    as "the script applied the files"
  assert list.map(recorded(shared, database), fn(row) { row.name })
    == ["0000_schema_migration", "0001_real"]
    as "the server reads the folder one level deep, and so does the script"
  assert database_support.printed(
      shared:,
      database:,
      query: "select to_regclass('in_a_subfolder') is null",
    )
    == "t"
}

pub fn a_file_that_would_end_the_transaction_or_run_concurrently_is_refused_before_any_file_runs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  list.each(
    [
      #("COMMIT", "create table ended (a int);\ncommit;\n"),
      #("BEGIN", "begin;\ncreate table ended (a int);\n"),
      #("ROLLBACK", "create table ended (a int);\n  rollback ;\n"),
      #(
        "START TRANSACTION",
        "start transaction;\ncreate table ended (a int);\n",
      ),
      #(
        "CONCURRENTLY",
        "create index concurrently ended on schema_migration (name);\n",
      ),
    ],
    fn(row) {
      let database =
        database_support.new_empty_database(on: shared, options: "")
      let output =
        failed_output(
          database_support.migrate_over(shared:, database:, extra: [
            #("0001_fine.sql", "create table fine (a int);\n"),
            #("0002_refused.sql", row.1),
          ]),
        )
      assert string.contains(output, "0002_refused.sql holds")
        || string.contains(output, "0002_refused.sql uses")
        as { "the script names the file it refused for " <> row.0 }
      assert string.contains(output, "one transaction") as "and says why"
      assert database_support.printed(
          shared:,
          database:,
          query: "select to_regclass('schema_migration') is null",
        )
        == "t"
        as "no file ran, the first one included: the folder is refused whole"
    },
  )
}

pub fn a_comment_or_a_function_body_is_no_statement_that_ends_the_transaction_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  let assert Ok(_) =
    database_support.migrate_over(shared:, database:, extra: [
      #(
        "0001_words.sql",
        "-- not run concurrently; no commit; here\ncreate function one() returns int language plpgsql as $$\nbegin\n  return 1;\nend $$;\n",
      ),
    ])
    as "the script applied a file whose comment and function body hold the words"
  assert database_support.printed(shared:, database:, query: "select one()")
    == "1"
}

pub fn a_file_whose_name_is_not_letters_digits_and_underscores_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  let output =
    failed_output(
      database_support.migrate_over(shared:, database:, extra: [
        #("0001 spaced.sql", "select 1;\n"),
      ]),
    )
  assert string.contains(output, "0001 spaced.sql is not a name of letters")
}

pub fn a_database_made_before_the_record_is_refused_until_it_is_adopted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_made_before_the_record(shared)
  let output =
    failed_output(
      database_support.migrate(with: shared.settings, database:, arguments: []),
    )
  assert string.contains(output, "--adopt")
    as "the script says to adopt the database, and applied nothing to it"
  let named = database_support.new_empty_database(on: shared, options: "")
  let assert Ok(_) =
    database_support.psql(with: shared.settings, database: named, arguments: [
      "-c",
      "create schema made_before; create table made_before.a_table (a int)",
    ])
    as "a table in a schema of its own"
  assert string.contains(
    failed_output(
      database_support.migrate(
        with: shared.settings,
        database: named,
        arguments: [],
      ),
    ),
    "--adopt",
  )
    as "tables in a schema other than public count: the database is refused, not built over"
}

pub fn the_move_is_recorded_in_the_transaction_that_runs_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database =
    database_support.database_before_migration(
      on: shared,
      called: "named_schemas",
    )
  let assert Ok(printed) =
    database_support.migrate(with: shared.settings, database:, arguments: [
      database_support.without_places,
    ])
    as "the move applies"
  assert string.contains(printed, "_named_schemas")
    as "the script applied the move"
  assert database_support.printed(
      shared:,
      database:,
      query: "select count(*) from migration.schema_migration where name like '%\\_named\\_schemas'",
    )
    == "1"
    as "its row is in the table the move put in the schema migration, written in the move's own transaction"
  assert migration.check(
      files: files(),
      recorded: Recorded(recorded(shared, database)),
    )
    == Ok(Nil)
    as "the record is whole: every file, with its hash"
  let assert Ok(again) =
    database_support.migrate(with: shared.settings, database:, arguments: [
      database_support.without_places,
    ])
    as "applying again succeeds"
  assert !string.contains(again, "applying") as "a second run applies nothing"
}

pub fn a_copy_that_lost_its_settings_is_refused_not_migrated_again_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  // A copy made with CREATE DATABASE ... TEMPLATE does not take the template's settings.
  let copy =
    database_support.new_empty_database(
      on: shared,
      options: "template \"" <> shared.template <> "\"",
    )
  let output =
    failed_output(
      database_support.migrate(
        with: shared.settings,
        database: copy,
        arguments: [],
      ),
    )
  assert string.contains(output, "search_path")
    as "the script names the setting the copy lost"
  assert !string.contains(output, "applying") as "and applied nothing"
  assert database_support.printed(
      shared:,
      database: copy,
      query: "select count(*) from information_schema.tables where table_schema = 'public'",
    )
    == "0"
    as "no second set of tables was built in public"
}

pub fn adopting_marks_the_first_four_migrations_applied_once_and_the_rest_apply_after_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_made_before_the_record(shared)
  let assert Ok(_) =
    database_support.migrate(with: shared.settings, database:, arguments: [
      "--adopt",
    ])
    as "the database is adopted"
  let adopted = recorded(shared, database)
  assert list.map(adopted, fn(row) { row.name })
    == ["0000_schema_migration", ..first_four]
    as "the record holds the first migration and the four, by name"
  assert list.all(adopted, fn(row) {
    let assert Ok(bytes) =
      simplifile.read_bits("priv/migrations/" <> row.name <> ".sql")
      as "the file reads"
    row.sha256 == digest.sha256(bytes)
  })
    as "each by the hash of its file's bytes"
  assert string.contains(
    failed_output(
      database_support.migrate(with: shared.settings, database:, arguments: [
        "--adopt",
      ]),
    ),
    "already has schema_migration",
  )
    as "a second adopt is refused: it is done once"
  let assert Ok(printed) =
    database_support.migrate(with: shared.settings, database:, arguments: [
      database_support.without_places,
    ])
    as "the newer files apply to the adopted database"
  assert string.contains(printed, "applying 0005_")
    as "the migration newer than the four applies"
  assert !string.contains(printed, "applying 0001")
    as "and the four are not applied again"
  assert migration.check(
      files: files(),
      recorded: Recorded(recorded(shared, database)),
    )
    == Ok(Nil)
    as "the adopted and migrated database holds exactly the files' migrations"
}

pub fn a_database_that_did_not_run_the_first_four_is_not_adopted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  let output =
    failed_output(
      database_support.migrate(with: shared.settings, database:, arguments: [
        "--adopt",
      ]),
    )
  assert string.contains(output, "did not run 0001 to 0004")
  assert result.is_error(
    database_support.psql(with: shared.settings, database:, arguments: [
      "-c",
      "select 1 from schema_migration",
    ]),
  )
    as "nothing was recorded"
}

/// A place file that gives each of these creatures the faction 218.
fn place_file(creatures: List(Int)) -> String {
  "insert into content.creature_faction (creature_id, faction_id, source) values\n"
  <> {
    list.map(creatures, fn(creature) {
      "  (" <> int.to_string(creature) <> ", 218, 'server_choice')"
    })
    |> string.join(",\n")
  }
  <> ";\n"
}

/// The script run on the database beside these place files, each a name and its text, after
/// the `migrations`.
fn run_with_places(
  shared: Shared,
  database: String,
  migrations: List(#(String, String)),
  places: List(#(String, String)),
) -> Result(String, database_support.CommandFailed) {
  database_support.apply_in_copy(
    shared:,
    database:,
    migrations:,
    places: Some(list.map(places, fn(place) { #(place.0 <> ".sql", place.1) })),
    arguments: [],
  )
}

/// The rows the planted places make, each `place:creature:faction`, in creature order.
fn planted(shared: Shared, database: String) -> List(String) {
  database_support.printed(
    shared:,
    database:,
    query: "select place || ':' || creature_id || ':' || faction_id from content.creature_faction where creature_id < 100 order by creature_id",
  )
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
}

/// The records of the places, each its name and its hash.
fn places_recorded(shared: Shared, database: String) -> List(Migration) {
  list.filter(recorded(shared, database), fn(row) {
    string.starts_with(row.name, "place/")
  })
}

pub fn a_changed_place_is_replaced_and_an_unchanged_one_is_skipped_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let stands =
    place_file([3])
    <> "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values\n  ('server_choice', 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 218, 218, 0, 0);\n"
  let spawn_of_b = fn() {
    database_support.printed(
      shared:,
      database:,
      query: "select id from content.spawn where place = 'b'",
    )
  }
  let assert Ok(first) =
    run_with_places(shared, database, [], [
      #("a", place_file([1, 2])),
      #("b", stands),
    ])
    as "both places apply"
  assert string.contains(first, "applying place/a")
    && string.contains(first, "applying place/b")
    as first
  let stand = spawn_of_b()
  let changed = [#("a", place_file([1, 4])), #("b", stands)]
  let assert Ok(second) = run_with_places(shared, database, [], changed)
    as "the changed place applies"
  assert string.contains(second, "applying place/a") as second
  assert !string.contains(second, "place/b") as second
  assert planted(shared, database) == ["a:1:218", "b:3:218", "a:4:218"]
    as "the changed place's rows are the file's, the others stay"
  assert stand != "" && spawn_of_b() == stand
    as "a place that was skipped keeps its rows, not copies of them"
  let assert Ok(third) = run_with_places(shared, database, [], changed)
    as "nothing to do"
  assert !string.contains(third, "place/") as third
}

pub fn every_place_goes_in_again_after_a_migration_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let places = [#("a", place_file([1])), #("b", place_file([3]))]
  let change = [
    #(
      "0999_change.sql",
      "update content.creature_faction set faction_id = 219 where creature_id in (1, 3);\n",
    ),
  ]
  let applied = ["a:1:218", "b:3:218"]
  let database = database_support.new_database(on: shared)
  let assert Ok(_) = run_with_places(shared, database, [], places)
    as "the places apply"
  let assert Ok(printed) = run_with_places(shared, database, change, places)
    as "the migration applies, then the places"
  assert string.contains(printed, "applying 0999_change")
    && string.contains(printed, "applying place/a")
    && string.contains(printed, "applying place/b")
    as printed
  assert planted(shared, database) == applied
    as "each place is its file again, over what the migration did to its rows"
  // A run that stopped after its migration and before the places.
  let database = database_support.new_database(on: shared)
  let assert Ok(_) = run_with_places(shared, database, [], places)
    as "the places apply"
  let assert Ok(_) =
    database_support.apply_in_copy(
      shared:,
      database:,
      migrations: change,
      places: None,
      arguments: [database_support.without_places],
    )
    as "the migration applies alone"
  assert planted(shared, database) == [] as "a migration leaves the places out"
  let assert Ok(printed) = run_with_places(shared, database, change, places)
    as "the next run"
  assert string.contains(printed, "applying place/a")
    && string.contains(printed, "applying place/b")
    as printed
  assert planted(shared, database) == applied
}

pub fn a_row_moves_from_a_place_to_a_migration_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(_) =
    run_with_places(shared, database, [], [#("a", place_file([1, 2]))])
    as "the place applies"
  let assert Error(_) =
    run_with_places(
      shared,
      database,
      [#("0999_moved.sql", place_file([2]) <> "select 1 / 0;\n")],
      [#("a", place_file([1]))],
    )
    as "a migration that fails"
  assert planted(shared, database) == ["a:1:218", "a:2:218"]
    as "leaves the place as it was"
  let assert Ok(_) =
    run_with_places(shared, database, [#("0999_moved.sql", place_file([2]))], [
      #("a", place_file([1])),
    ])
    as "the migration holds the row the place gave up"
  assert planted(shared, database) == ["a:1:218", ":2:218"]
}

pub fn a_renamed_place_and_a_row_moved_between_places_apply_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(_) =
    run_with_places(shared, database, [], [
      #("a", place_file([1, 2])),
      #("b", place_file([3])),
    ])
    as "the places apply"
  // `a` is now `c`, and its second row is `b`'s, which comes before `c` by name.
  let assert Ok(_) =
    run_with_places(shared, database, [], [
      #("b", place_file([3, 2])),
      #("c", place_file([1])),
    ])
    as "no row is in the way of its new place"
  assert planted(shared, database) == ["c:1:218", "b:2:218", "b:3:218"]
  assert list.map(places_recorded(shared, database), fn(row) { row.name })
    == ["place/b", "place/c"]
}

pub fn a_place_with_no_file_loses_its_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(_) =
    run_with_places(shared, database, [], [
      #("a", place_file([1])),
      #("b", place_file([3])),
    ])
    as "the places apply"
  let assert Ok(printed) =
    run_with_places(shared, database, [], [#("b", place_file([3]))])
    as "the run without the file"
  assert string.contains(printed, "removing place/a") as printed
  assert planted(shared, database) == ["b:3:218"]
  assert list.map(places_recorded(shared, database), fn(row) { row.name })
    == ["place/b"]
}

/// A place file with one Soldier event and one attacker of it.
const soldier_place =
  "insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source) values
  (92, 17748, 5000, 'server_choice');
insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source) values
  (92, 1, 17974, 9, 51, 21, 0, 0, 0, false, 'server_choice');
"

pub fn places_go_out_before_the_soldier_table_exists_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let next = [#("9999_next.sql", "select 1;")]
  let stood = fn() {
    database_support.printed(
      shared:,
      database:,
      query: "select place || ':' || event_id from content.soldier_event_attacker",
    )
    |> string.trim
  }
  let assert Ok(_) =
    run_with_places(shared, database, [], [#("a", soldier_place)])
    as "the place applies"
  let assert Ok(printed) =
    run_with_places(shared, database, next, [#("a", soldier_place)])
    as "a migration run takes the place out and puts it back"
  assert string.contains(printed, "applying 9999_next") as printed
  assert stood() == "a:92"
  // A database from before the tables: the places go out before the migration that makes
  // them, so the run must not delete from a table that is not there.
  let assert Ok(tables) =
    simplifile.read("priv/migrations/0193_soldier_events.sql")
    as "the migration that makes the tables"
  let assert Ok(defended) =
    simplifile.read("priv/migrations/0196_soldier_defended.sql")
    as "the migration that adds the defended units"
  let before = database_support.new_database(on: shared)
  let assert Ok(_) =
    run_with_places(shared, before, [], [#("b", place_file([3]))])
    as "the places apply"
  let assert Ok(_) =
    database_support.psql(with: shared.settings, database: before, arguments: [
      "-c",
      "drop table content.soldier_event_defended, content.soldier_event_attacker, content.soldier_event",
      "-c",
      "delete from schema_migration where name in ('0193_soldier_events', '0196_soldier_defended')",
    ])
    as "the tables and their record are gone"
  let assert Ok(printed) =
    run_with_places(
      shared,
      before,
      [
        #("0193_soldier_events.sql", tables),
        #("0196_soldier_defended.sql", defended),
        ..next
      ],
      [#("b", place_file([3]))],
    )
    as "the run succeeds with no Soldier table"
  assert string.contains(printed, "applying 0193_soldier_events") as printed
}

pub fn a_bad_line_is_named_and_leaves_every_place_as_it_was_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(_) =
    run_with_places(shared, database, [], [
      #("a", place_file([1])),
      #("b", place_file([3])),
    ])
    as "the places apply"
  let before = places_recorded(shared, database)
  let output =
    failed_output(
      run_with_places(shared, database, [], [
        #("a", place_file([1, 4])),
        #(
          "b",
          "insert into content.creature_faction (creature_id, faction_id, source) values\n  (5, 218, 'nobody');\n",
        ),
      ]),
    )
  assert string.contains(output, "priv/places/b.sql:2:")
    as { "the file and the line are named: " <> output }
  assert planted(shared, database) == ["a:1:218", "b:3:218"]
    as "the good file before it changed nothing either"
  assert places_recorded(shared, database) == before
}

pub fn two_runs_at_once_apply_a_place_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let held =
    content_support.hold(
      db: content_support.connect(database:),
      under: fn(connection) {
        let assert Ok(_) =
          pog.query("lock table schema_migration in exclusive mode")
          |> pog.execute(connection)
          as "the record was locked"
        Nil
      },
    )
  let ended = process.new_subject()
  list.each([1, 2], fn(_) {
    process.spawn(fn() {
      process.send(
        ended,
        run_with_places(shared, database, [], [#("a", place_file([1]))]),
      )
    })
  })
  event_wait.until("both runs to wait for the record", fn() {
    database_support.printed(
      shared:,
      database:,
      query: "select count(*) from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock' and pid <> pg_backend_pid()",
    )
    == "2"
  })
  content_support.let_go(held:)
  let printed =
    list.map([1, 2], fn(_) {
      let assert Ok(printed) =
        open_wait.received(from: ended, what: "a run to end")
        as "each run succeeds"
      printed
    })
  assert list.count(printed, string.contains(_, "applying place/a")) == 1
    as string.join(printed, "\n")
  assert planted(shared, database) == ["a:1:218"]
}

pub fn a_missing_places_folder_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let run = fn(arguments) {
    database_support.apply_in_copy(
      shared:,
      database:,
      migrations: [],
      places: None,
      arguments:,
    )
  }
  let output = failed_output(run([]))
  assert string.contains(output, "priv/places")
    && string.contains(output, database_support.without_places)
    as output
  let assert Ok(_) = run([database_support.without_places])
    as "a run that asks for no place needs no folder"
  Nil
}

pub fn a_place_file_that_ends_the_transaction_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  list.each(
    ["begin;", "commit;", "  rollback ;", "start transaction;"],
    fn(line) {
      let output =
        failed_output(
          run_with_places(shared, database, [], [
            #("a", place_file([1])),
            #("b", place_file([3]) <> line <> "\n"),
          ]),
        )
      assert string.contains(output, "b.sql holds")
        && string.contains(output, "one transaction")
        as { line <> ": " <> output }
      assert planted(shared, database) == [] as { line <> ": nothing went in" }
    },
  )
}

/// The columns migrations 0040 and 0045 add to character_item carry a comment that says
/// what the column is, with no change-log words. Their types and checks are the
/// migrations' own; the store tests write and read each column and refuse a negative value.
pub fn the_item_columns_the_migrations_add_carry_a_comment_without_change_log_words_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  list.each(["charges", "expires_at_unix_ms"], fn(column) {
    let assert Ok(printed) =
      database_support.psql(with: shared.settings, database:, arguments: [
        "-At",
        "-c",
        "select col_description('character_item'::regclass, ordinal_position) from information_schema.columns where table_name = 'character_item' and column_name = '"
          <> column
          <> "'",
      ])
      as "the catalogue reads"
    let comment = string.trim(printed)
    assert comment != "" as { column <> " has a comment" }
    assert list.all(
      ["no longer", "used to", "not yet", "for now", "so far"],
      fn(word) { !string.contains(string.lowercase(comment), word) },
    )
      as {
        column <> "'s comment says what the column is, with no change-log words"
      }
  })
}

/// A column that is null for the rows saved before it existed has no default, so a
/// statement that makes a row must write it. Every nullable column the migrations leave
/// in the schema is read from the catalogue.
pub fn a_nullable_column_has_no_default_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(printed) =
    database_support.psql(with: shared.settings, database:, arguments: [
      "-At",
      "-c",
      "select table_name || '.' || column_name from information_schema.columns where table_schema in ('account', 'character', 'content', 'migration') and is_nullable = 'YES' and column_default is not null order by 1",
    ])
    as "the catalogue reads"
  assert string.trim(printed) == ""
    as { "nullable columns with a default: " <> string.trim(printed) }
}
