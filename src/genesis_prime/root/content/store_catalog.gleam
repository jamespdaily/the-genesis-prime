//// The item store's three content tables as the server reads them at start: three queries,
//// the rows handed to the pure check (genesis_prime/character/item_store/store_catalog
//// `select`), and the catalog put into one persistent term under the load's key.
////
//// ```
//// content.load ─▶ rows(db) ─▶ store_catalog.select(rows, tables) ─▶ put(key, catalog)
//// ```
////
//// - **The queries** are `sql/load_store_categories.sql`, `load_store_groups.sql` and
////   `load_store_offers.sql`, run by the load's own pool before the tree starts; nothing
////   queries the tables during play.

import genesis_prime/character/item_store/store_catalog.{
  type Catalog, type Rows, CategoryRow, CostRow, GroupRow, OfferRow, Rows,
}
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/root/content/sql
import gleam/list
import gleam/result
import pog

/// The catalog's name in a term.
const table = "store_catalog"

/// Every row of the three tables, each in id order, or what `failed` makes of the table whose
/// query failed and the reason.
pub fn rows(
  db db: pog.Connection,
  failed failed: fn(String) -> fn(pog.QueryError) -> error,
) -> Result(Rows, error) {
  use categories <- result.try(
    sql.load_store_categories(db) |> result.map_error(failed("store_category")),
  )
  use groups <- result.try(
    sql.load_store_groups(db) |> result.map_error(failed("store_group")),
  )
  use offers <- result.map(
    sql.load_store_offers(db) |> result.map_error(failed("store_offer")),
  )
  Rows(
    categories: list.map(categories.rows, fn(row) {
      CategoryRow(
        category_id: row.category_id,
        parent_id: row.parent_id,
        position: row.position,
        visible: row.visible,
        name: row.name,
        description: row.description,
      )
    }),
    groups: list.map(groups.rows, fn(row) {
      GroupRow(
        group_id: row.group_id,
        name: row.name,
        description: row.description,
        display_flags: row.display_flags,
        display_info_id: row.display_info_id,
        category_ids: row.category_ids,
        positions: row.positions,
      )
    }),
    offers: list.map(offers.rows, fn(row) {
      OfferRow(
        offer_id: row.offer_id,
        group_id: row.group_id,
        name: row.name,
        description: row.description,
        display_flags: row.display_flags,
        omnibits: CostRow(
          price: row.omnibits,
          list: row.omnibits_list,
          off: row.omnibits_off,
        ),
        protobucks: CostRow(
          price: row.protobucks,
          list: row.protobucks_list,
          off: row.protobucks_off,
        ),
        account_item_ids: row.account_item_ids,
        counts: row.counts,
      )
    }),
  )
}

/// Writes the catalog under the key, once.
pub fn put(key key: Key, catalog catalog: Catalog) -> Nil {
  store.put_content(key:, table:, id: 0, value: catalog)
}

/// The catalog the load put under the key.
pub fn catalog(key key: Key) -> Catalog {
  store.content(key:, table:, id: 0)
}
