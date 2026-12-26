//// Made-up rows for the item store's tests: none is from the offer list the store sells.
//// The things the offers hold are rows of the client's AccountItem table, and the
//// display is a row of its StoreDisplayInfo table.

import genesis_prime/character/item_store/store_catalog.{
  type CategoryRow, type CostRow, type GroupRow, type OfferRow, type Rows,
  CategoryRow, CostRow, GroupRow, OfferRow, Rows,
}
import gleam/option.{None, Some}

/// AccountItem rows the server hands over: a game item, an account entitlement and a
/// sum of an account currency.
pub const item_thing = 28

pub const entitlement_thing = 726

pub const currency_thing = 85

/// AccountItem rows every take of which is refused: a character's entitlement, an instant
/// event, a currency the client counts from the held entries and a row that gives nothing.
pub const character_entitlement_thing = 2

pub const instant_thing = 5

pub const counted_currency_thing = 22

pub const nothing_thing = 170

/// A StoreDisplayInfo row.
pub const display_info = 159

/// A category under `parent`; 26 is the store's root.
pub fn category(id id: Int, parent parent: Int) -> CategoryRow {
  CategoryRow(
    category_id: id,
    parent_id: parent,
    position: 1,
    visible: True,
    name: "Made-up category",
    description: "A category the test made up.",
  )
}

/// A tile listed first in category 27.
pub fn group(id id: Int) -> GroupRow {
  GroupRow(
    group_id: id,
    name: "Made-up tile",
    description: "A tile the test made up.",
    display_flags: 2,
    display_info_id: 0,
    category_ids: [27],
    positions: [1],
  )
}

/// A price at the list price.
pub fn at_list(price: Int) -> CostRow {
  CostRow(price: Some(price), list: Some(price), off: None)
}

/// Not sold for this currency.
pub const not_sold = CostRow(price: None, list: None, off: None)

/// An offer of one game item, sold for 2 OmniBits and 30 Protobucks.
pub fn offer(id id: Int, group group: Int) -> OfferRow {
  OfferRow(
    offer_id: id,
    group_id: group,
    name: "Made-up offer",
    description: "An offer the test made up.",
    display_flags: 4,
    omnibits: at_list(2),
    protobucks: at_list(30),
    account_item_ids: [item_thing],
    counts: [1],
  )
}

/// Categories 27 under the root and 28 under it, one tile and one offer.
pub fn rows() -> Rows {
  Rows(
    categories: [category(id: 27, parent: 26), category(id: 28, parent: 27)],
    groups: [group(id: 1)],
    offers: [offer(id: 10, group: 1)],
  )
}
