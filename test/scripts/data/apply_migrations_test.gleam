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

import genesis_prime
import genesis_prime/platform/digest
import genesis_prime/platform/migration.{type Migration, Migration, Recorded}
import gleam/list
import gleam/result
import gleam/string
import simplifile
import support/database_support.{type Shared}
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
    database_support.migrate(with: shared.settings, database:, arguments: [])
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
    database_support.migrate(with: shared.settings, database:, arguments: [])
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
    database_support.migrate(with: shared.settings, database:, arguments: [])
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
    database_support.migrate(with: shared.settings, database:, arguments: [])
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
