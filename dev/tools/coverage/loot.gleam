//// The coverage measure's row for loot: how many of the fighting creatures have a drop
//// list and how many have none. Stub.

import genesis_prime/data/table/loader/store.{type Tables}
import gleam/int
import gleam/list
import gleam/result
import pog
import tools/coverage/sql

/// The row of the measure from the database's spawns and lists.
pub fn row(
  db db: pog.Connection,
  tables _tables: Tables,
) -> Result(String, pog.QueryError) {
  use returned <- result.try(sql.loot_creatures(db))
  let with_list = list.count(returned.rows, fn(row) { row.has_list })
  let without_list = list.length(returned.rows) - with_list
  Ok(
    "Loot: "
    <> int.to_string(with_list)
    <> " fighting creatures have a drop list, "
    <> int.to_string(without_list)
    <> " have none",
  )
}
