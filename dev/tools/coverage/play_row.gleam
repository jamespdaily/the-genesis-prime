//// The common shape of a coverage row that reads the play database (`PGHOST`, `PGPORT`, `PGUSER`,
//// `PGPASSWORD` and `PGDATABASE`): run the row's query on the pool the run opened once, and say why
//// when it cannot.

import genesis_prime/platform/store/worker
import gleam/result
import pog
import tools/dev_database

/// The play database's pool as the run opened it, once for every row that reads the database
/// (`dev_database.connect`), or why it could not: a row whose pool failed says so in its own text.
pub type Pool =
  Result(pog.Connection, dev_database.Failure)

/// The row for the play database, or the sentence that says why it cannot be measured: `pool` is the
/// run's pool, `what` names the row ("loot"), `reads` what the connection is for ("read the spawns and
/// the drop lists") and `tables` the tables the row needs.
pub fn report(
  pool pool: Pool,
  what what: String,
  reads reads: String,
  tables tables: String,
  row row: fn(pog.Connection) -> Result(String, pog.QueryError),
) -> String {
  case result.try(pool, fn(_) { Error(dev_database.DatabaseDown) }) {
    Error(failure) ->
      "The "
      <> what
      <> " coverage needs the play database: "
      <> dev_database.describe(failure, reads)
    Ok(db) ->
      case row(db) {
        Ok(text) -> text
        Error(error) ->
          "The "
          <> what
          <> " coverage needs the "
          <> tables
          <> " (run the migrations and the imports on the play database): "
          <> worker.describe_query_error(error)
      }
  }
}
