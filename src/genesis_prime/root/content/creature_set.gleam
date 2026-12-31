//// The creature_set table as the server reads it at start: one query for every row, the
//// rows handed to the pure check (genesis_prime/shared/creature/creature_set `select`), and
//// the sets put into one persistent term under the load's key.
////
//// ```
//// content.load ─▶ rows(db) ─▶ creature_set.select(rows, tables) ─▶ put(key, sets)
////                                                                   ├─▶ the spawns' start (set_id of each spawn)
////                                                                   ├─▶ the kill credit (QuestRules.creature_sets)
////                                                                   ├─▶ the quest talks and the checklist index of a unit
////                                                                   └─▶ the counted virtual-item goals (virtual_pane)
//// ```
////
//// - **The query** is `sql/load_creature_sets.sql`, run by the load's own pool before the
////   tree starts; nothing queries the table during play.

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/root/content/sql
import genesis_prime/shared/creature/creature_set.{type Row, type Sets, Row}
import gleam/list
import gleam/result
import pog

/// The table's name in the log.
pub const table = creature_set.table

/// Every row of the creature_set table, in creature id order, or why the query failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_creature_sets(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(creature_id: row.creature_id, set_id: row.set_id)
    })
  })
}

/// Writes the sets under the key, once.
pub fn put(key key: Key, sets sets: Sets) -> Nil {
  store.put_content(key:, table: creature_set.table, id: 0, value: sets)
}

/// The sets the load put under the key. The load puts the term before the tree starts, so a
/// reader that finds none is a bug and crashes.
pub fn sets(key key: Key) -> Sets {
  store.content(key:, table: creature_set.table, id: 0)
}
