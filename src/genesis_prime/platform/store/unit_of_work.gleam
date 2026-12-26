//// A unit of work on the store's pool: one transaction that Postgres ends before the asker
//// ends the worker, and what a unit that gave no rows failed by. The store's workers
//// (genesis_prime/platform/store/worker) run every request through it.

import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/sql
import gleam/int
import gleam/result
import pog

/// What a worker runs its units on: the pool, and the moment (the node's monotonic
/// milliseconds) at which the asker ends the worker.
pub type Pool {
  Pool(connection: pog.Connection, ends_at_ms: Int)
}

/// The time a unit of work may run in the database: what is left of the time to the
/// moment its asker ends the worker, less a margin for the answer to reach the asker. The
/// margin is `margin_ms` or half the time left, whichever is smaller, so a short ask (a
/// final save on a server stop) still runs and still ends before the asker ends the worker.
/// `Error(Nil)` when less than 1 ms is left, since 0 would turn Postgres's limit off. The
/// most is Postgres's own largest `statement_timeout`.
pub fn time_left_ms(
  ends_at_ms ends_at_ms: Int,
  now_ms now_ms: Int,
  margin_ms margin_ms: Int,
) -> Result(Int, Nil) {
  let remaining_ms = ends_at_ms - now_ms
  case remaining_ms >= 1 {
    False -> Error(Nil)
    True ->
      Ok(int.min(
        remaining_ms - int.min(margin_ms, remaining_ms / 2),
        longest_limit_ms,
      ))
  }
}

/// Postgres's largest `statement_timeout`, 2^31 - 1 ms, which a longer limit would be
/// refused above (error 22023).
const longest_limit_ms = 2_147_483_647

/// The most of a deadline kept for the answer to reach the asker: a unit's limit ends this
/// many milliseconds before the asker ends the worker, or half the time left if that is
/// less. A server guess: nothing in the client or a recording says how long an answer takes,
/// and 500 ms is far above the measured time of a statement.
pub const margin_ms = 500

/// One value as the rows of a statement that gave it.
pub fn one(value: value) -> pog.Returned(value) {
  pog.Returned(count: 1, rows: [value])
}

/// Runs the work on one connection of the pool in a transaction: it commits when
/// the work gives rows and rolls back when it gives an error, which is the
/// error given.
pub fn in_transaction(
  pool: Pool,
  work: fn(pog.Connection) -> Result(pog.Returned(row), pog.QueryError),
) -> Result(pog.Returned(row), pog.QueryError) {
  in_unit(pool, work)
  |> result.map_error(fn(error) {
    case error {
      pog.TransactionQueryError(error) | pog.TransactionRolledBack(error) ->
        error
    }
  })
}

/// What a unit's transaction gives when its limit could not be set or its work failed.
type Unit(error) {
  LimitNotSet(error: pog.QueryError)
  WorkFailed(error: error)
}

/// Runs the work in a transaction whose first statement limits every statement after it
/// to the time left to the ask's deadline less its margin (`set local statement_timeout`),
/// read after the connection is taken, so the wait for it counts,
/// so a statement that waits for a row lock another transaction holds is ended by Postgres
/// (error 57014, which `attempt` makes `Unreachable`) before the asker ends the worker.
/// Without it Postgres leaves the backend waiting after the worker is gone, as it does not
/// look for a client that has gone while it waits. When no time is left no connection is
/// taken, and the answer is a query that timed out. Every transaction of a request opens
/// here.
pub fn in_unit(
  pool: Pool,
  work: fn(pog.Connection) -> Result(value, error),
) -> Result(value, pog.TransactionError(error)) {
  case time_left_ms(pool.ends_at_ms, runtime.monotonic_ms(), margin_ms) {
    Error(Nil) -> Error(pog.TransactionQueryError(pog.QueryTimeout))
    Ok(_) ->
      pog.transaction(pool.connection, fn(connection) {
        // The time left is read again here, as the wait for a connection took some.
        case time_left_ms(pool.ends_at_ms, runtime.monotonic_ms(), margin_ms) {
          Error(Nil) -> Error(LimitNotSet(error: pog.QueryTimeout))
          Ok(left_ms) ->
            case limit_statements(connection, left_ms) {
              Ok(Nil) -> result.map_error(work(connection), WorkFailed)
              Error(error) -> Error(LimitNotSet(error:))
            }
        }
      })
      |> result.map_error(fn(error) {
        case error {
          pog.TransactionQueryError(error) -> pog.TransactionQueryError(error)
          pog.TransactionRolledBack(LimitNotSet(error:)) ->
            pog.TransactionQueryError(error)
          pog.TransactionRolledBack(WorkFailed(error:)) ->
            pog.TransactionRolledBack(error)
        }
      })
  }
}

/// Ends any statement of the transaction that runs longer than `left_ms`. The number is in
/// the text, as Postgres takes no parameter in `set`, and is always above 0, which would
/// turn the limit off.
fn limit_statements(
  connection: pog.Connection,
  left_ms: Int,
) -> Result(Nil, pog.QueryError) {
  pog.query("set local statement_timeout = " <> int.to_string(left_ms))
  |> pog.execute(connection)
  |> result.replace(Nil)
}

/// Why a unit of work on the pool gave no rows.
pub type Failure {
  /// The pool is not running, no connection can be had or the query timed out.
  Unreachable
  /// The database refused a change for a constraint, whose name and error are
  /// here.
  Refused(constraint: String, error: pog.QueryError)
  /// The database failed the query in a way no request expects, with its error:
  /// a bug in the query or the schema, which `query` ends the worker for. Only
  /// the probe's read of `schema_migration` reads it, to tell a database
  /// without the table, or one it cannot read, from a database that is away.
  Unexpected(error: pog.QueryError)
}

/// Runs one read on the pool and gives its rows, or `Error(Nil)` for the
/// failures that answer `Unavailable`. Any other error is a bug in the query
/// or the schema, and ends the worker.
pub fn query(
  run: fn() -> Result(pog.Returned(row), pog.QueryError),
) -> Result(List(row), Nil) {
  case attempt(run) {
    Ok(rows) -> Ok(rows)
    Error(Unreachable) -> Error(Nil)
    Error(Refused(error:, ..)) | Error(Unexpected(error:)) -> exit_with(error)
  }
}

/// Runs one unit of work on the pool and gives its rows, or why it gave none:
/// the pool not running, as when it restarts, a connection that cannot be had
/// and a query that timed out are `Unreachable`, a constraint the database
/// refused is `Refused`, and any other error is `Unexpected`, which every
/// caller but the probe's read of the record ends the worker with.
pub fn attempt(
  run: fn() -> Result(pog.Returned(row), pog.QueryError),
) -> Result(List(row), Failure) {
  case unless_pool_not_running(run) {
    Error(Nil) -> Error(Unreachable)
    Ok(Error(pog.ConnectionUnavailable)) | Ok(Error(pog.QueryTimeout)) ->
      Error(Unreachable)
    Ok(Error(pog.PostgresqlError(code: "57014", ..))) -> Error(Unreachable)
    Ok(Ok(pog.Returned(rows:, ..))) -> Ok(rows)
    Ok(Error(pog.ConstraintViolated(constraint:, ..) as error)) ->
      Error(Refused(constraint:, error:))
    Ok(Error(pog.PostgresqlError(..) as error))
    | Ok(Error(pog.UnexpectedArgumentCount(..) as error))
    | Ok(Error(pog.UnexpectedArgumentType(..) as error))
    | Ok(Error(pog.UnexpectedResultType(..) as error)) ->
      Error(Unexpected(error:))
  }
}

@external(erlang, "genesis_prime_store_unit_of_work_ffi", "unless_pool_not_running")
fn unless_pool_not_running(run: fn() -> a) -> Result(a, Nil)

/// Ends the worker with the error as its exit reason. A query failing in the
/// database or in decoding its rows is a bug in the query or the schema, and
/// the asker gets `EndedBeforeAnswer`.
@external(erlang, "erlang", "exit")
pub fn exit_with(reason: pog.QueryError) -> a

/// Why a transaction of more than one write rolled back: the database failed a statement, or a
/// statement changed nothing.
pub type RolledBack {
  Failed(pog.QueryError)
  Unchanged
}

/// The one row a statement of a transaction returns; no row is a statement that changed nothing.
pub fn changed(
  returned: Result(pog.Returned(row), pog.QueryError),
) -> Result(row, RolledBack) {
  case returned {
    Ok(pog.Returned(rows: [], ..)) -> Error(Unchanged)
    Ok(pog.Returned(rows: [row], ..)) -> Ok(row)
    Ok(_) -> panic as "the statement returns one row at most"
    Error(error) -> Error(Failed(error))
  }
}

/// `attempt` of a transaction that a statement may roll back for changing nothing: it gives no
/// row, as a statement of its own that matched none does.
pub fn attempt_transaction(
  transaction: fn() ->
    Result(pog.Returned(row), pog.TransactionError(RolledBack)),
) -> Result(List(row), Failure) {
  attempt(fn() {
    case transaction() {
      Ok(returned) -> Ok(returned)
      Error(pog.TransactionQueryError(error))
      | Error(pog.TransactionRolledBack(Failed(error))) -> Error(error)
      Error(pog.TransactionRolledBack(Unchanged)) ->
        Ok(pog.Returned(count: 0, rows: []))
    }
  })
}

/// One request as one transaction on the character's row lock (lock_character_for_save.sql):
/// `work` runs after the lock and its error rolls all of it back. `Unchanged` answers `not_held`,
/// a refusing check or key `refused` of its constraint, and `Error(Nil)` is the database away.
pub fn on_character_lock(
  pool pool: Pool,
  account_id account_id: Int,
  character_id character_id: Int,
  not_held not_held: answer,
  refused refused: fn(String) -> answer,
  work work: fn(pog.Connection) -> Result(answer, RolledBack),
) -> Result(answer, Nil) {
  let attempted =
    attempt_transaction(fn() {
      in_unit(pool, fn(connection) {
        use _ <- result.try(
          sql.lock_character_for_save(connection, character_id, account_id)
          |> result.map_error(Failed),
        )
        result.map(work(connection), one)
      })
    })
  case attempted {
    Ok([answer]) -> Ok(answer)
    Ok([]) -> Ok(not_held)
    Ok(_) -> panic as "a transaction gives one answer"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) -> Ok(refused(constraint))
    Error(Unexpected(error:)) -> exit_with(error)
  }
}
