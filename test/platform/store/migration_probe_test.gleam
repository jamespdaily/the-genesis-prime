//// The store's probe of the database's migration record, on the one case no rule sees: the
//// record is there and this connection cannot find it, because the database lost its
//// `search_path` setting (a copy made with `CREATE DATABASE ... TEMPLATE` does not take it).
//// Postgres's own catalog tells that case from a database with no record, so the probe asks it.
//// The two sibling cases (no record table, a record of another shape) are in
//// `account_store_test`.

import genesis_prime/platform/migration
import genesis_prime/platform/store/worker
import gleam/erlang/process
import gleam/string
import platform/store/account_store_support
import support/database_support
import support/event_wait
import tools/owned_test

pub fn a_database_without_its_search_path_is_refused_with_that_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(Nil) =
    database_support.execute(
      on: shared,
      sql: "alter database \"" <> database <> "\" reset search_path",
    )
    as "the database lost its setting"
  // Not `start_store_in`, which waits for a database that is ready: this one is refused.
  let store =
    account_store_support.start_store_on(database_support.config(
      for: shared.settings,
      database:,
      pool_name: process.new_name("account_pool"),
      pool_size: 2,
    ))
  // The pool starts connecting after the store does, and a probe before then is `Unreached`.
  event_wait.until("the probe to reach the database", fn() {
    account_store_support.probed(store) != worker.Unreached
  })
  let assert worker.Reached(recorded:) = account_store_support.probed(store)
    as "the database answered, so the probe reached it"
  assert recorded == migration.NotOnSearchPath
    as "the record is in the schema migration, which this connection does not search: not a database with no record, whose advice is --adopt"
  let assert Error(refusal) = migration.check(files: [], recorded:)
  assert refusal == migration.RecordNotOnSearchPath
  assert !string.contains(migration.describe(refusal), "--adopt")
    as "adopting would record the first migrations a second time, in a new table"
  account_store_support.stop(store)
}
