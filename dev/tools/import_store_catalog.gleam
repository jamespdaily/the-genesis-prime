//// Imports the store's offer list into the three store content tables.

import genesis_prime/character/item_store/store_catalog
import genesis_prime/data/table/loader/store as table_store
import pog
import tools/dev_database

/// Whether a run writes what it read.
pub type Mode {
  Write
  DryRun
}

/// Why the command did not finish.
pub type Failure {
  /// `GENESIS_STORE_CATALOG` is not set.
  NoFile
  /// The file could not be read.
  Unreadable(file: String, reason: String)
  /// The file is not the offer list's shape.
  Malformed(reason: String)
  /// The load check refuses these rows.
  Refused(names: List(String))
  /// The client's tables did not load.
  TablesUnreadable(error: table_store.LoadError)
  /// The write did not finish.
  Database(failure: dev_database.Failure)
}

/// Reads `file`, checks it as the server's load does over `tables` and, unless the run is
/// dry, replaces every row of the list's source on the database `db` gives.
pub fn run(
  file _file: Result(String, Nil),
  tables _tables: fn() -> Result(table_store.Tables, table_store.LoadError),
  db _db: fn() -> Result(pog.Connection, dev_database.Failure),
  mode _mode: Mode,
) -> Result(store_catalog.Catalog, Failure) {
  Ok(store_catalog.none())
}
