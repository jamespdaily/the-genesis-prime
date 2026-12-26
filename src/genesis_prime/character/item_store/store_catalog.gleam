//// The item store's catalog: the rows of the three content tables checked against the
//// client's tables (`select`), and the catalog as the client is sent it.

import genesis_prime/character/account_inventory
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/message/store_category.{type StoreCategory}
import genesis_prime/data/message/store_offer_group.{type StoreOfferGroup}
import genesis_prime/data/table/loader/store as table_store
import gleam/option.{type Option}

/// The most bytes the body of one 0x98B holds.
pub const part_bytes = 16_000

/// One row of the store_category table.
pub type CategoryRow {
  CategoryRow(
    category_id: Int,
    parent_id: Int,
    position: Int,
    visible: Bool,
    name: String,
    description: String,
  )
}

/// One row of the store_group table: one tile.
pub type GroupRow {
  GroupRow(
    group_id: Int,
    name: String,
    description: String,
    display_flags: Int,
    display_info_id: Int,
    category_ids: List(Int),
    positions: List(Int),
  )
}

/// What an offer costs in one currency: the price asked, the list price and the discount
/// in percent. All are `None` when the offer is not sold for that currency.
pub type CostRow {
  CostRow(price: Option(Int), list: Option(Int), off: Option(Float))
}

/// One row of the store_offer table.
pub type OfferRow {
  OfferRow(
    offer_id: Int,
    group_id: Int,
    name: String,
    description: String,
    display_flags: Int,
    omnibits: CostRow,
    protobucks: CostRow,
    account_item_ids: List(Int),
    counts: List(Int),
  )
}

/// The rows of the three tables.
pub type Rows {
  Rows(
    categories: List(CategoryRow),
    groups: List(GroupRow),
    offers: List(OfferRow),
  )
}

/// An offer that is not listed: the first thing in it the server cannot hand over, and why.
pub type LeftOut {
  LeftOut(
    offer_id: Int,
    account_item_id: Int,
    why: account_inventory.Unsupported,
  )
}

/// The catalog as the client is sent it: the categories, the tiles already cut into the
/// parts that each go in one 0x98B, how many offers they hold and the offers left out.
/// Every end time is 0 until the answer sets it.
pub type Catalog {
  Catalog(
    categories: List(StoreCategory),
    parts: List(List(StoreOfferGroup)),
    listed: Int,
    left_out: List(LeftOut),
  )
}

/// A catalog with nothing in it.
pub fn none() -> Catalog {
  Catalog(categories: [], parts: [], listed: 0, left_out: [])
}

/// The catalog of the rows over the client's tables, or every refusal.
pub fn select(
  rows _rows: Rows,
  tables _tables: table_store.Tables,
) -> Result(Catalog, List(Refusal)) {
  Ok(none())
}

/// What the start's log says of the catalog.
pub fn coverage(catalog _catalog: Catalog) -> String {
  ""
}
