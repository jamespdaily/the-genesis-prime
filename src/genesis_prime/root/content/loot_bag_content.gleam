//// The loot_bag_content table as the server reads it at start: one query, the rows handed to the
//// pure check (genesis_prime/shared/item/loot_bag_content `select`), and the contents put into
//// one persistent term under the load's key.
////
//// ```
//// content.load ─▶ rows(db) ─▶ loot_bag_content.select(rows, tables) ─▶ put(key, contents)
//// ```
////
//// - **The query** is `sql/load_loot_bag_contents.sql`, run by the load's own pool before the
////   tree starts; nothing queries the table during play.

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/root/content/sql
import genesis_prime/shared/item/loot_bag_content.{
  type BagContents, type Row, Row,
}
import gleam/list
import gleam/result
import pog

/// Every row in bag and item order, or why the query failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_loot_bag_contents(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(
        bag_item2_id: row.bag_item2_id,
        item2_id: row.item2_id,
        drops: row.drops,
      )
    })
  })
}

/// Writes the contents under the key, once.
pub fn put(key key: Key, contents contents: BagContents) -> Nil {
  store.put_content(key:, table: loot_bag_content.table, id: 0, value: contents)
}

/// The contents the load put under the key. The load puts the term before the tree starts, so a
/// reader that finds none is a bug and crashes.
pub fn contents(key key: Key) -> BagContents {
  store.content(key:, table: loot_bag_content.table, id: 0)
}
