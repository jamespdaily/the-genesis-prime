//// The fence against a service's late writes: one row for each service in
//// `"character".service_writer` holds the writer epoch. A settle raises the epoch and then
//// reads; a write holds the row while its epoch is still the current one. So a write either
//// commits before a settle reads or changes nothing, however late it runs and even when the
//// service that asked for it is gone.
////
//// ```
//// settle: update epoch + 1 ──▶ read                         one transaction
//// write:  select epoch = its own, for share ──▶ the work    one transaction
////                                   └─ no row ──▶ Stale, the work does not run
//// ```

import genesis_prime/platform/store/sql
import genesis_prime/platform/store/unit_of_work.{type Pool, type RolledBack}
import gleam/result
import pog

/// What a fenced write came to.
pub type Fenced(value) {
  /// A settle raised the epoch first: the work did not run.
  Stale
  Ran(value)
}

/// Raises the service's writer epoch and then runs `read`, giving the new epoch and what was
/// read as the one row. It waits for every write that holds the epoch's row.
pub fn settle(
  pool pool: Pool,
  service service: String,
  read read: fn(pog.Connection) -> Result(value, pog.QueryError),
) -> Result(pog.Returned(#(Int, value)), pog.QueryError) {
  unit_of_work.in_transaction(pool, fn(connection) {
    use raised <- result.try(sql.raise_service_writer_epoch(connection, service))
    let epoch = case raised.rows {
      [sql.RaiseServiceWriterEpochRow(epoch:)] -> epoch
      _ -> panic as "a service that settles has its writer row"
    }
    use value <- result.map(read(connection))
    unit_of_work.one(#(epoch, value))
  })
}

/// Runs `work` in a transaction that holds the service's writer epoch at `epoch`, giving what
/// came of it as the one row.
pub fn fenced(
  pool pool: Pool,
  service service: String,
  epoch epoch: Int,
  work work: fn(pog.Connection) -> Result(value, pog.QueryError),
) -> Result(pog.Returned(Fenced(value)), pog.QueryError) {
  unit_of_work.in_transaction(pool, fn(connection) {
    under_epoch(connection, service, epoch, failed: fn(error) { error }, work:)
  })
}

/// `fenced` for work of more than one write, which a statement that changes nothing rolls
/// back (`unit_of_work.Unchanged`): read it with `unit_of_work.attempt_transaction`.
pub fn fenced_transaction(
  pool pool: Pool,
  service service: String,
  epoch epoch: Int,
  work work: fn(pog.Connection) -> Result(value, RolledBack),
) -> Result(pog.Returned(Fenced(value)), pog.TransactionError(RolledBack)) {
  unit_of_work.in_unit(pool, fn(connection) {
    under_epoch(connection, service, epoch, failed: unit_of_work.Failed, work:)
  })
}

/// Runs `work` while the service's writer row, which it locks, holds `epoch`; `failed` makes
/// the error of a lock that could not be asked.
fn under_epoch(
  connection: pog.Connection,
  service: String,
  epoch: Int,
  failed failed: fn(pog.QueryError) -> error,
  work work: fn(pog.Connection) -> Result(value, error),
) -> Result(pog.Returned(Fenced(value)), error) {
  use held <- result.try(
    sql.lock_service_writer(connection, service, epoch)
    |> result.map_error(failed),
  )
  case held.rows {
    [] -> Ok(unit_of_work.one(Stale))
    _ ->
      result.map(work(connection), fn(value) { unit_of_work.one(Ran(value)) })
  }
}
