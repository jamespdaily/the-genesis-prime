//// The place_goal_marker table as the server reads it at start: one query for every row, the
//// rows handed to the pure check (genesis_prime/character/quest/place_goal_marker `select`),
//// and each goal's places put into one persistent term under the load's key.
////
//// ```
//// content.load ─▶ rows(db) ─▶ place_goal_marker.select(rows, tables) ─▶ put(key, places)
////                                                                        └─▶ ScriptRows.stored_places
//// ```

import genesis_prime/character/quest/place_goal_marker.{type Row, Row}
import genesis_prime/character/quest/place_objective.{type StoredPlace}
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/root/content/sql
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import pog

/// Every row of the place_goal_marker table, in goal order, or why the query failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_place_goal_markers(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(
        objective_id: row.objective_id,
        world_location2_id: row.world_location2_id,
        // The column holds 0 for a row without a reach.
        reach: case row.reach {
          0.0 -> None
          reach -> Some(reach)
        },
      )
    })
  })
}

/// Writes each goal's places under the key, once.
pub fn put(key key: Key, places places: Dict(Int, List(StoredPlace))) -> Nil {
  store.put_content(key:, table: place_goal_marker.table, id: 0, value: places)
}

/// The places the load put under the key. The load puts the term before the tree starts, so a
/// reader that finds none is a bug and crashes.
pub fn places(key key: Key) -> Dict(Int, List(StoredPlace)) {
  store.content(key:, table: place_goal_marker.table, id: 0)
}
