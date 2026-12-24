//// A server pointed at a database that has not run exactly the migration files
//// it was built with refuses to start. Expected values come from these places.
//// - The card's test: a database missing the newest migration makes the
////   server refuse to start, exit non-zero and name it, and the same database
////   fully migrated starts. Each other kind of refusal (an applied migration
////   edited, a recorded migration with no file, no record, a record that cannot
////   be read) is decided by `genesis_prime/platform/migration` and tested in
////   `migration_test`; the reading of the record is tested in
////   `account_store_test`. A node here is one way the node ends.
//// - A database that is down when the server starts is logged as unreachable
////   and asked again; once it answers, it is checked as at start: all present
////   prints the ready line then, and a missing migration ends the node with
////   status 1 naming it (the server's choice).
//// - A node that ends because `main` stopped ends with status 1
////   (`genesis_prime/root/application`, `sigterm_test`), and prints its ready line
////   only when the server can serve (`genesis_prime/platform/readiness`).
//// - The newest migration is the last file of `priv/migrations` in name order.
//// Each test starts a node of its own (`serving_node`) on a database of its
//// own.

import genesis_prime
import gleam/list
import gleam/string
import root/serving_node.{LateDatabase, Serving}
import support/database_support
import support/recording_support
import tools/owned_test
import unitest

/// What the node prints when the server can serve: the start of its ready
/// line.
const ready_line = "serves the STS login on port"

/// The name of the last migration file, which is the newest.
fn newest_migration() -> String {
  let assert Ok(newest) = list.last(genesis_prime.load_migrations())
    as "the folder holds migrations"
  newest.name
}

/// Runs `change` on the database, as the administrator of the test's server.
fn change(database: String, change: String) -> Nil {
  let assert Ok(_) =
    database_support.psql(
      with: database_support.shared().settings,
      database:,
      arguments: ["-c", change],
    )
    as "the change to the database ran"
  Nil
}

/// Starts a node on a fully migrated database of its own after `change` has
/// run on it, and hands the node to `body`.
fn with_node_after(
  change sql: String,
  body body: fn(serving_node.Node) -> a,
) -> a {
  use folder <- recording_support.in_folder
  let database = database_support.new_database(on: database_support.shared())
  change(database, sql)
  body(serving_node.start(mode: Serving, folder:, database:))
}

/// Fails the test unless the node ended with status 1, printed `reason`, and
/// printed no ready line.
fn assert_refused(node: serving_node.Node, reason reason: String) -> Nil {
  assert serving_node.await_exit(node) == 1
    as "the server refused to start: the node ended with status 1"
  let printed = serving_node.output(node)
  assert string.contains(printed, reason)
    as "the node named the migration and what is wrong with it"
  assert !string.contains(printed, ready_line)
    as "no ready line was printed for a server that refused to start"
}

// Whole server: a real node started on a database missing its newest migration ends with status 1 naming it and prints no ready line
pub fn a_database_missing_the_newest_migration_refuses_the_server_and_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let newest = newest_migration()
  use node <- with_node_after(
    change: "delete from schema_migration where name = '" <> newest <> "'",
  )
  assert_refused(node, reason: "has not run the migration " <> newest)
}

// Whole server: a real node started on a fully migrated database prints its ready line and ends with status 0 at SIGTERM
pub fn the_same_database_fully_migrated_starts_the_server_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use node <- with_node_after(change: "select 1")
  assert serving_node.await_output(node, ready_line)
    as "the node printed its ready line: the recorded migrations are the files"
  serving_node.terminate(node)
  assert serving_node.await_exit(node) == 0
    as "SIGTERM ends the node with status 0"
}

/// Starts a node on a database that does not exist yet, waits for it to log
/// the database as unreachable, makes the database as a copy of the migrated
/// template after `change` (run on it once made), and hands the node to
/// `body`.
fn with_late_node(
  change sql: String,
  body body: fn(serving_node.Node) -> a,
) -> a {
  use folder <- recording_support.in_folder
  let shared = database_support.shared()
  let database = database_support.unused_name(on: shared)
  let node = serving_node.start(mode: LateDatabase, folder:, database:)
  assert serving_node.await_output(node, "the database is unreachable")
    as "the node gave up its first ask and logged the database as unreachable"
  assert !string.contains(serving_node.output(node), ready_line)
    as "no ready line while the database is down"
  // The change is made under another name and the database is renamed after,
  // so the node never finds the database before the change.
  let made = database_support.unused_name(on: shared)
  database_support.copy_of_template(on: shared, name: made)
  change(made, sql)
  let assert Ok(Nil) =
    database_support.execute(
      on: shared,
      sql: "alter database \"" <> made <> "\" rename to \"" <> database <> "\"",
    )
    as "the database was renamed to the name the node asks for"
  body(node)
}

// Whole server: a real node started while the database is down keeps asking and prints its ready line once the migrated database answers
pub fn a_database_down_at_start_that_comes_up_migrated_gets_the_ready_line_late_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use node <- with_late_node(change: "select 1")
  assert serving_node.await_output(node, ready_line)
    as "the node kept asking, and printed its ready line once the migrated database answered"
  serving_node.terminate(node)
  assert serving_node.await_exit(node) == 0
    as "SIGTERM ends the node with status 0"
}

// Whole server: a real node started while the database is down ends with status 1 naming the migration when the database that comes up lacks one
pub fn a_database_down_at_start_that_comes_up_missing_a_migration_ends_the_node_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let newest = newest_migration()
  use node <- with_late_node(
    change: "delete from schema_migration where name = '" <> newest <> "'",
  )
  assert_refused(node, reason: "has not run the migration " <> newest)
}
