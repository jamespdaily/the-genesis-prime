//// What the sweep expects of each stocked item, from the client's raw Item2 rows and the joined
//// type, category and family rows alone. Every figure a test names was read from those rows
//// (`gleam run -m tools/table_rows -- Item2 <ids>`), never from the server's price code.

import bots/vendor_sweep/expect.{type Expected}
import genesis_prime/character/vendor/vendor.{ItemRow}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import gleam/int
import gleam/list
import support/client_tables
import support/vendor_sweep_support
import tools/owned_test
import unitest

/// The Item2 of a deprecated item three of the seven vendors list first.
const deprecated_item = 12_078

/// The one expectation of an item at a vendor, from the client's rows.
fn the_item(item item: Int) -> Expected {
  let assert Ok([expected]) =
    expect.of_rows(tables: client_tables.shared(), rows: [
      ItemRow(creature_id: 28_739, position: 1, item_id: item),
    ])
    as "the client's tables hold the item's rows"
  expected
}

/// Item2 12078 holds flags 0x4000, which the client calls deprecated, so the load leaves it out
/// of the vendor's stock and the sweep expects the window not to list it.
pub fn expect_a_deprecated_item_is_not_offered_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(row) =
    item2.get(tables: client_tables.shared(), id: Item2Id(deprecated_item))
    as "Item2 holds 12078"
  assert int.bitwise_and(row.flags, 0x4000) == 0x4000
    as "the client's row 12078 holds the flag 0x4000"
  let expected = the_item(item: deprecated_item)
  assert !expected.offered as "an item with the flag is not offered"
  assert expect.buy_word(expected:) == "not offered"
    as "its buy is expected to find no row in the window"
  assert !expected.sellable as "a deprecated item is not sold to a vendor"
}

/// Item2 20791 holds buyFromVendorStackCount 5, so a lot of it is 5 items.
pub fn expect_a_lot_is_the_buy_stack_count_of_the_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(row) =
    item2.get(tables: client_tables.shared(), id: Item2Id(20_791))
    as "Item2 holds 20791"
  assert row.buy_from_vendor_stack_count == 5
    as "the client's row 20791 holds buyFromVendorStackCount 5"
  assert the_item(item: 20_791).lot == 5 as "a lot is the row's count"
}

/// Items 14838 and 12044 hold buyFromVendorStackCount 1, so a lot is one item, and
/// maxStackCount 50 and 2, which the expectation keeps as the stack limit.
pub fn expect_a_lot_of_one_and_the_stack_limit_of_the_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let stimpack = the_item(item: 14_838)
  assert #(stimpack.lot, stimpack.stack_limit) == #(1, 50)
    as "Item2 14838: buyFromVendorStackCount 1, maxStackCount 50"
  let other = the_item(item: 12_044)
  assert #(other.lot, other.stack_limit) == #(1, 2)
    as "Item2 12044: buyFromVendorStackCount 1, maxStackCount 2"
}

/// A row that names a currency in a buy slot is priced in that currency, which the sweep does
/// not read: it is classed as not a credit buy and never priced as credits. The row is the
/// client's row 14838 with its first currency type changed to 2 (renown).
pub fn expect_a_priced_item_of_another_currency_is_not_a_credit_buy_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(row) =
    item2.get(tables: client_tables.shared(), id: Item2Id(14_838))
    as "Item2 holds 14838"
  assert row.currency_type_id0 == 0 && row.currency_type_id1 == 0
    as "the client's row prices 14838 by the computed credit price"
  let credits =
    expect.of_item(
      creature_id: 28_739,
      position: 2,
      item: row,
      joined_flags: 0x20,
    )
  assert credits.credit_buy
    as "both buy currency columns unused is a credit buy"
  assert expect.buy_word(expected: credits) == "bought"
  let edited =
    expect.of_item(
      creature_id: 28_739,
      position: 2,
      item: item2.Item2(..row, currency_type_id0: 2, currency_amount0: 100),
      joined_flags: 0x20,
    )
  assert !edited.credit_buy
    as "a buy slot naming a currency is not a credit buy"
  assert expect.buy_word(expected: edited) == "not a credit buy"
    as "such an item is never silently priced"
}

/// Each of the 21 items the window lists holds joined flags with 0x20 and a family that is
/// not Quest Item, so the sale is expected `sold`. A row of the Quest Item family (24) or one
/// whose joined flags lack 0x20 is expected `refused 23`.
pub fn expect_the_sale_word_of_each_offered_item_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let offered =
    list.filter(vendor_sweep_support.expectations(), fn(expected) {
      expected.offered
    })
  let items = list.unique(list.map(offered, fn(expected) { expected.item2_id }))
  assert list.length(items) == 21
    as "the seven vendors list the same 21 offered items"
  list.each(offered, fn(expected) {
    assert expected.sellable
      as { "item " <> int.to_string(expected.item2_id) <> " is sellable" }
    assert expect.sale_word(expected:) == "sold"
  })
  let assert Ok(row) =
    item2.get(tables: client_tables.shared(), id: Item2Id(14_838))
    as "Item2 holds 14838"
  let quest =
    expect.of_item(
      creature_id: 28_739,
      position: 2,
      item: item2.Item2(..row, item2_family_id: 24),
      joined_flags: 0x20,
    )
  assert expect.sale_word(expected: quest) == "refused 23"
    as "a Quest Item family is not bought by a vendor"
  let unflagged =
    expect.of_item(creature_id: 28_739, position: 2, item: row, joined_flags: 0)
  assert expect.sale_word(expected: unflagged) == "refused 23"
    as "joined flags without 0x20 are not bought by a vendor"
}

/// The 150 `vendor_item` rows of migration 0023 each have one expectation: 147 are offered and
/// the three that are not are the deprecated 12078 at position 1 of the three vendors whose
/// page lists 22 items (27039, 28739 and 33905).
pub fn expect_one_line_for_each_of_the_150_rows_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let rows = vendor_sweep_support.item_rows()
  assert list.length(rows) == 150
    as "migration 0023 inserts 150 vendor_item rows"
  let expectations = vendor_sweep_support.expectations()
  assert list.length(expectations) == 150 as "one expectation for each row"
  assert list.map(expectations, fn(expected) {
      #(expected.creature_id, expected.position, expected.item2_id)
    })
    == list.map(rows, fn(row) { #(row.creature_id, row.position, row.item_id) })
    as "in the rows' order"
  let #(offered, not_offered) =
    list.partition(expectations, fn(expected) { expected.offered })
  assert list.length(offered) == 147 as "147 offered"
  assert list.map(not_offered, fn(expected) {
      #(expected.creature_id, expected.position, expected.item2_id)
    })
    == [
      #(27_039, 1, deprecated_item),
      #(28_739, 1, deprecated_item),
      #(33_905, 1, deprecated_item),
    ]
    as "three are not offered: the deprecated item first on three pages"
}
