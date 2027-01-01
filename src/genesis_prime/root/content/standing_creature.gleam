//// The standing_creature table as the server reads it at start: one query for every row,
//// handed to the pure check (genesis_prime/character/quest/standing_creature `select`), whose
//// creatures the load starts its spawns with. Nothing reads them during play.

import genesis_prime/character/quest/standing_creature.{type Row, Row}
import genesis_prime/root/content/sql
import gleam/list
import gleam/result
import pog

/// Every row of the standing_creature table, in creature id order, or why the query failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_standing_creatures(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(creature_id: row.creature_id, objective_id: row.objective_id)
    })
  })
}
