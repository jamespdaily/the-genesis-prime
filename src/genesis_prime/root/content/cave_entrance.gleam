//// The cave_entrance table as the server reads it at start: a stub that reads no row.

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/unit/movement/pad.{type Pads, type Row}
import pog

/// The table's name in the log and in a term.
pub const table = pad.table

/// Every row of the cave_entrance table, in event order, or why the query failed.
pub fn rows(db _db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  Ok([])
}

/// Writes the pads under the key, once.
pub fn put(key key: Key, pads pads: Pads) -> Nil {
  store.put_content(key:, table:, id: 0, value: pads)
}

/// The pads the load put under the key.
pub fn pads(key key: Key) -> Pads {
  store.content(key:, table:, id: 0)
}
