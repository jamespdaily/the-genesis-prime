//// The creature_drop_list and creature_drop tables as the server reads them at start:
//// one query, the rows handed to the pure check (genesis_prime/shared/creature/creature_drop
//// `select`), and the lists put into one persistent term under the load's key.
////
//// ```
//// content.load ─▶ rows(db) ─▶ creature_drop.select(rows, tables) ─▶ put(key, lists)
//// ```
////
//// - **The query** is `sql/load_creature_drops.sql`, run by the load's own pool before the
////   tree starts; nothing queries the tables during play.

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/root/content/sql
import genesis_prime/shared/creature/creature_drop.{
  type DropLists, type Row, Row,
}
import gleam/list
import gleam/result
import pog

/// Every list no import has retired with its rows, in creature and item order, or why the
/// query failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_creature_drops(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(
        creature_id: row.creature_id,
        list_id: row.list_id,
        kills: row.kills,
        rank_guess: row.rank_guess,
        item2_id: row.item2_id,
        drops: row.drops,
      )
    })
  })
}

/// Writes the lists under the key, once.
pub fn put(key key: Key, lists lists: DropLists) -> Nil {
  store.put_content(key:, table: creature_drop.table, id: 0, value: lists)
}

/// The lists the load put under the key. The load puts the term before the tree starts, so a
/// reader that finds none is a bug and crashes.
pub fn lists(key key: Key) -> DropLists {
  store.content(key:, table: creature_drop.table, id: 0)
}
