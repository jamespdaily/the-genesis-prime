//// The zone_exit table as the server reads it at start: one query for every row. The rows go
//// to the pure check (genesis_prime/shared/player/zone_exit `select`), and the exits are put
//// under the load's key, where tables that name the key read them.
////
//// ```
//// content.load ─▶ rows(db) ─▶ zone_exit.select(rows, tables) ─▶ zone_exit.put(key, exits)
//// a rule that holds those tables ─▶ genesis_prime/shared/player/zone_exit: read
//// ```
////
//// - **The query** is `sql/load_zone_exits.sql`, run by the load's own pool before the tree
////   starts; nothing queries the table during play.

import genesis_prime/root/content/sql
import genesis_prime/shared/player/zone_exit.{type Row, Row}
import gleam/list
import gleam/result
import pog

/// Every row of the zone_exit table, in key order, or why the query failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_zone_exits(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(
        creature_id: row.creature_id,
        world_location2_id: row.world_location2_id,
        objective_id: row.objective_id,
      )
    })
  })
}
