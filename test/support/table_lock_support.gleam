//// A lock on a whole table, held by a transaction of a connection of the test's own, so a
//// statement of the server on that table waits (`account_store_test`, `game_wire_info_test`).
//// A plain read does not wait for a row's lock (`load_wait_lock.hold`), so a test that holds a
//// read back locks the table.

import gleam/erlang/process
import pog
import tools/open_wait

/// A lock on a table held by a transaction of another connection.
pub type Lock {
  Lock(release: process.Subject(Nil), committed: process.Subject(Nil))
}

/// Locks `table` in a transaction of another connection of `pool`, until `release_lock`.
/// Returns once the lock is held.
pub fn lock_table(pool pool: pog.Connection, table table: String) -> Lock {
  let locked = process.new_subject()
  let committed = process.new_subject()
  let _locker =
    process.spawn(fn() {
      let release = process.new_subject()
      let assert Ok(Nil) =
        pog.transaction(pool, fn(connection) {
          let assert Ok(_) =
            pog.query("lock table " <> table <> " in access exclusive mode")
            |> pog.execute(connection)
            as "the table was locked"
          process.send(locked, release)
          let Nil =
            open_wait.received(
              from: release,
              what: "the test to release the lock",
            )
          Ok(Nil)
        })
        as "the locking transaction ran"
      process.send(committed, Nil)
    })
  let release = open_wait.received(from: locked, what: "the table is locked")
  Lock(release:, committed:)
}

/// Releases the lock and returns once its transaction has committed, so the
/// pool the test stops next has no commit still on the wire.
pub fn release_lock(lock: Lock) -> Nil {
  process.send(lock.release, Nil)
  open_wait.received(
    from: lock.committed,
    what: "the locking transaction committed",
  )
}
