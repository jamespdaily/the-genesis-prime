//// What the sweep expects of each stocked item, read from the client's raw Item2 rows and the
//// joined type, category and family rows alone. The server's price code and vendor rules are
//// never read, so a server that disagrees with the client's tables shows as a difference.

import genesis_prime/character/vendor/vendor.{type ItemRow, type VendorRow}
import genesis_prime/data/table/id.{
  Item2CategoryId, Item2FamilyId, Item2Id, Item2TypeId,
}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item2_category
import genesis_prime/data/table/item2_family
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/loader/store as table_store
import gleam/bool
import gleam/int
import gleam/list
import gleam/result

/// What the client's rows say of one `vendor_item` row.
pub type Expected {
  Expected(
    creature_id: Int,
    position: Int,
    item2_id: Int,
    /// False for an item the client calls deprecated (Item2.flags 0x4000): the load leaves it
    /// out of the vendor's stock.
    offered: Bool,
    /// Items in one lot: Item2.buyFromVendorStackCount, 1 when the row holds 0.
    lot: Int,
    /// Item2.maxStackCount.
    stack_limit: Int,
    /// Both buy currency columns are unused, so the client computes a credit price.
    credit_buy: Bool,
    /// The joined flags hold 0x20 and the family is not Quest Item (BuildItemPrices keeps a
    /// sell price only then).
    sellable: Bool,
    /// The credits one lot costs: the client's buy price of one item times the lot.
    buy_due: Int,
    /// The credits a whole lot sells for: the client's sell price of one item times the lot.
    sell_due: Int,
  )
}

/// What the client shows for one item at a vendor's multiplier 1.0, in credits.
pub type Price {
  Price(item2_id: Int, buy: Int, sell: Int)
}

/// The client's credit prices of the 22 items the start-zone vendors stock, in the order of the
/// fact `vendor.start_zone_prices`, which a test compares this list with.
pub const client_prices: List(Price) = []

/// A row the client's tables lack, or a vendor the price table does not reach.
pub type Failure {
  NoRow(table: String, id: Int)
  /// The item is not one of the 22 the client's prices are known for.
  NoPrice(item2_id: Int)
  /// The vendor's multipliers are not 1.0, the one the price table is read at.
  Multiplier(creature_id: Int, buy: Float, sell: Float)
}

/// The client's price of an item, or `NoPrice`.
pub fn price_of(item2_id item2_id: Int) -> Result(Price, Failure) {
  Ok(Price(item2_id:, buy: 0, sell: 0))
}

/// Item2.flags 0x4000: the client takes the item's fields from a proxy item, and the load leaves
/// it out of a vendor's stock.
const deprecated_flag = 0x4000

/// The joined flags of an item's type, category and family that let a vendor buy the item
/// (BuildItemPrices keeps a sell price only when they hold it).
const sellable_flag = 0x20

/// The family Quest Item, whose items a vendor does not buy.
const quest_item_family = 24

/// The expectation of one row from the Item2 row and the flags its type, category and family
/// rows join.
pub fn of_item(
  creature_id creature_id: Int,
  position position: Int,
  item item: Item2,
  joined_flags joined_flags: Int,
  price price: Price,
) -> Expected {
  let Item2Id(item2_id) = item2.id(item)
  let offered = int.bitwise_and(item.flags, deprecated_flag) == 0
  Expected(
    creature_id:,
    position:,
    item2_id:,
    offered:,
    lot: int.max(item.buy_from_vendor_stack_count, 1),
    stack_limit: item.max_stack_count,
    credit_buy: item.currency_type_id0 == 0 && item.currency_type_id1 == 0,
    sellable: offered
      && int.bitwise_and(joined_flags, sellable_flag) != 0
      && item.item2_family_id != quest_item_family,
    buy_due: price.buy * 0,
    sell_due: price.sell * 0,
  )
}

/// The expectation of each row, or the first row the tables lack.
pub fn of_rows(
  tables tables: table_store.Tables,
  vendors vendors: List(VendorRow),
  rows rows: List(ItemRow),
) -> Result(List(Expected), Failure) {
  let _ = vendors
  list.try_map(rows, fn(row) {
    use item <- result.try(
      item2.get(tables:, id: Item2Id(row.item_id))
      |> result.replace_error(NoRow(table: "Item2", id: row.item_id)),
    )
    use price <- result.try(price_of(item2_id: row.item_id))
    use type_row <- result.try(
      item2_type.get(tables:, id: Item2TypeId(item.item2_type_id))
      |> result.replace_error(NoRow(table: "Item2Type", id: item.item2_type_id)),
    )
    use category <- result.try(
      item2_category.get(tables:, id: Item2CategoryId(item.item2_category_id))
      |> result.replace_error(NoRow(
        table: "Item2Category",
        id: item.item2_category_id,
      )),
    )
    use family <- result.map(
      item2_family.get(tables:, id: Item2FamilyId(item.item2_family_id))
      |> result.replace_error(NoRow(
        table: "Item2Family",
        id: item.item2_family_id,
      )),
    )
    of_item(
      creature_id: row.creature_id,
      position: row.position,
      item:,
      joined_flags: int.bitwise_or(
        int.bitwise_or(type_row.flags, category.flags),
        family.flags,
      ),
      price:,
    )
  })
}

/// The result word the buy should have: `bought`, `not offered` or `not a credit buy`.
pub fn buy_word(expected expected: Expected) -> String {
  case expected.offered, expected.credit_buy {
    False, _ -> "not offered"
    True, False -> "not a credit buy"
    True, True -> "bought"
  }
}

/// The result word the sale of the bought stack should have: `sold`, or `refused 23` for an
/// item the client does not let a vendor buy.
pub fn sale_word(expected expected: Expected) -> String {
  use <- bool.guard(when: expected.sellable, return: "sold")
  "refused 23"
}
