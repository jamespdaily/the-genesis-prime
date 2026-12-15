//// What the sweep expects of each stocked item, read from the client's raw Item2 rows and the
//// joined type, category and family rows alone. The server's price code and vendor rules are
//// never read, so a server that disagrees with the client's tables shows as a difference.

import genesis_prime/character/vendor/vendor.{type ItemRow}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/loader/store as table_store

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
  )
}

/// A row the client's tables lack.
pub type Failure {
  NoRow(table: String, id: Int)
}

/// The expectation of one row from the Item2 row and the flags its type, category and family
/// rows join.
pub fn of_item(
  creature_id _creature_id: Int,
  position _position: Int,
  item _item: Item2,
  joined_flags _joined_flags: Int,
) -> Expected {
  panic as "the vendor sweep's expectation is not built"
}

/// The expectation of each row, or the first row the tables lack.
pub fn of_rows(
  tables _tables: table_store.Tables,
  rows _rows: List(ItemRow),
) -> Result(List(Expected), Failure) {
  panic as "the vendor sweep's expectation is not built"
}

/// The result word the buy should have: `bought`, `not offered` or `not a credit buy`.
pub fn buy_word(expected _expected: Expected) -> String {
  panic as "the vendor sweep's expectation is not built"
}

/// The result word the sale of the bought stack should have: `sold`, or `refused 23` for an
/// item the client does not let a vendor buy.
pub fn sale_word(expected _expected: Expected) -> String {
  panic as "the vendor sweep's expectation is not built"
}
