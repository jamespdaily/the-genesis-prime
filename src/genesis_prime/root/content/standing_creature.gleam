//// The standing_creature table as the server reads it at start: one query for every row,
//// handed to the pure check (genesis_prime/character/quest/standing_creature `select`), whose
//// creatures the load starts its spawns with. Its touch goals are put into one persistent
//// term under the load's key, for the units and the quest rule.

import genesis_prime/character/quest/standing_creature.{type Row, Row}
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/world/touch_goal.{type TouchGoal}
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

/// Writes the touch goals of the rows under the key, once.
pub fn put_touch_goals(key key: Key, goals goals: List(TouchGoal)) -> Nil {
  store.put_content(key:, table: standing_creature.table, id: 0, value: goals)
}

/// The touch goals the load put under the key. The load puts the term before the tree
/// starts, so a reader that finds none is a bug and crashes.
pub fn touch_goals(key key: Key) -> List(TouchGoal) {
  store.content(key:, table: standing_creature.table, id: 0)
}
