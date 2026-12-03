//// The common shape of a coverage row that reads the play database (`PGHOST`, `PGPORT`, `PGUSER`,
//// `PGPASSWORD` and `PGDATABASE`): connect, run the row's query, and say why when it cannot.

import genesis_prime/platform/store/worker
import pog
import tools/dev_database

/// The row for the play database, or the sentence that says why it cannot be measured: `what` names the row
/// ("loot"), `reads` what the connection is for ("read the spawns and the drop lists") and `tables` the tables
/// the row needs.
pub fn report(
  what what: String,
  reads reads: String,
  tables tables: String,
  row row: fn(pog.Connection) -> Result(String, pog.QueryError),
) -> String {
  case dev_database.connect() {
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
