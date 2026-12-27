//// What the sweep expects of each stocked item, from the client's raw Item2 rows and the joined
//// type, category and family rows alone. Every figure a test names was read from those rows
//// (`gleam run -m tools/table_rows -- Item2 <ids>`), never from the server's price code.

import bots/vendor_sweep/expect.{type Expected}
import genesis_prime/character/vendor/vendor.{ItemRow, VendorRow}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import gleam/int
import gleam/list
import gleam/string
import support/client_tables
import support/fact_file
import support/vendor_sweep_support
import tools/owned_test
import unitest

/// The Item2 of a deprecated item three of the vendors list first.
const deprecated_item = 12_078

/// The one expectation of an item at a vendor, from the client's rows.
fn the_item(item item: Int) -> Expected {
  let assert Ok([expected]) =
    expect.of_rows(
      tables: client_tables.shared(),
      vendors: [
        VendorRow(
          creature_id: 28_739,
          buy_multiplier: 1.0,
          sell_multiplier: 1.0,
        ),
      ],
      rows: [ItemRow(creature_id: 28_739, position: 1, item_id: item)],
    )
    as "the client's tables hold the item's rows"
  expected
}

/// The client's price of an item, from the table the expectation holds.
fn price_of(item item: Int) -> expect.Price {
  let assert Ok(price) = expect.price_of(item2_id: item)
    as "the client's price table holds the item"
  price
}

/// The prices the facts `vendor.start_zone_prices` and `vendor.circuit_goods_prices` state.
fn fact_prices() -> List(expect.Price) {
  list.append(
    prices_of(record: "vendor.start_zone_prices"),
    prices_of(record: "vendor.circuit_goods_prices"),
  )
}

/// The prices a fact's statement lists: after the colon, groups split by `;` and `,`, each group
/// some Item2 ids then `buy/sell`.
fn prices_of(record record: String) -> List(expect.Price) {
  let assert Ok(statement) = fact_file.statement(record:)
    as { "the fact file holds " <> record }
  let assert Ok(#(_, listed)) = string.split_once(statement, "): ")
    as "the statement lists the prices after its colon"
  string.split(string.drop_end(listed, 1), on: "; ")
  |> list.flat_map(string.split(_, on: ", "))
  |> list.flat_map(fn(group) {
    let assert [prices, ..ids] = list.reverse(string.split(group, on: " "))
      as "a group ends in its prices"
    let assert Ok(#(buy, sell)) = string.split_once(prices, "/")
      as "the prices are buy/sell"
    let assert Ok(buy) = int.parse(buy) as "the buy price is a number"
    let assert Ok(sell) = int.parse(sell) as "the sell price is a number"
    list.reverse(ids)
    |> list.map(fn(id) {
      let assert Ok(item2_id) = int.parse(id) as "an id is a number"
      expect.Price(item2_id:, buy:, sell:)
    })
  })
}

/// The table the expectation holds is the facts': the same 52 ids with the same buy and sell
/// prices at multiplier 1.0, so a change to a fact or to the table alone fails.
pub fn the_client_price_table_equals_the_price_facts_test() -> Nil {
  use <- owned_test.run(10_000)
  let fact = fact_prices()
  assert list.length(fact) == 52 as "the facts give 22 items and 30"
  assert expect.client_prices == fact
    as "the table holds each id, buy price and sell price of the facts, in their order"
}

/// The client's rows of the 30 circuit craft's goods name credits and an amount, which is the buy
/// price the table holds, and a buy of one is a credit buy.
pub fn expect_a_row_that_names_credits_costs_its_amount_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let goods = prices_of(record: "vendor.circuit_goods_prices")
  assert list.length(goods) == 30
  list.each(goods, fn(price) {
    let label = "item " <> int.to_string(price.item2_id)
    let assert Ok(row) =
      item2.get(tables: client_tables.shared(), id: Item2Id(price.item2_id))
      as label
    assert #(row.currency_type_id0, row.currency_type_id1, row.currency_amount0)
      == #(1, 0, price.buy)
      as label
    let expected = the_item(item: price.item2_id)
    assert expected.credit_buy && expected.buy_due == price.buy as label
  })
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
  let price = price_of(item: 14_838)
  let credits =
    expect.of_item(
      creature_id: 28_739,
      position: 2,
      item: row,
      joined_flags: 0x20,
      price:,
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
      price:,
    )
  assert !edited.credit_buy
    as "a buy slot naming a currency is not a credit buy"
  assert expect.buy_word(expected: edited) == "not a credit buy"
    as "such an item is never silently priced"
}

/// Each of the 51 items the windows list holds joined flags with 0x20 and a family that is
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
  assert list.length(items) == 51
    as "the start-zone vendors list 21 offered items and the circuit craft's vendors 30"
  list.each(offered, fn(expected) {
    assert expected.sellable
      as { "item " <> int.to_string(expected.item2_id) <> " is sellable" }
    assert expect.sale_word(expected:) == "sold"
  })
  let assert Ok(row) =
    item2.get(tables: client_tables.shared(), id: Item2Id(14_838))
    as "Item2 holds 14838"
  let price = price_of(item: 14_838)
  let quest =
    expect.of_item(
      creature_id: 28_739,
      position: 2,
      item: item2.Item2(..row, item2_family_id: 24),
      joined_flags: 0x20,
      price:,
    )
  assert expect.sale_word(expected: quest) == "refused 23"
    as "a Quest Item family is not bought by a vendor"
  let unflagged =
    expect.of_item(
      creature_id: 28_739,
      position: 2,
      item: row,
      joined_flags: 0,
      price:,
    )
  assert expect.sale_word(expected: unflagged) == "refused 23"
    as "joined flags without 0x20 are not bought by a vendor"
}

/// The 315 `vendor_item` rows the migrations insert (150 of 0023, 165 of 0123) each have one
/// expectation: 312 are offered and the three that are not are the deprecated 12078 at position 1 of the three vendors whose
/// page lists 22 items (27039, 28739 and 33905).
pub fn expect_one_line_for_each_vendor_item_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let rows = vendor_sweep_support.item_rows()
  assert list.length(rows) == 315
    as "migrations 0023 and 0123 insert 315 vendor_item rows"
  let expectations = vendor_sweep_support.expectations()
  assert list.length(expectations) == 315 as "one expectation for each row"
  assert list.map(expectations, fn(expected) {
      #(expected.creature_id, expected.position, expected.item2_id)
    })
    == list.map(rows, fn(row) { #(row.creature_id, row.position, row.item_id) })
    as "in the rows' order"
  let #(offered, not_offered) =
    list.partition(expectations, fn(expected) { expected.offered })
  assert list.length(offered) == 312 as "312 offered"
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

/// Each of the 315 rows holds the credits one lot costs and the credits the lot sells for: the
/// fact's price of one item times the row's lot (`UI/Vendor/Vendor.lua` lines 420-452: the sum
/// shown for a sale is the sell price times the stack size). Item 20791 comes in lots of 5, so
/// it costs 65 and sells for 5; 12078 is not offered and the client shows it no sell price.
pub fn expect_each_row_holds_the_due_credits_of_one_lot_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let fact = fact_prices()
  let expectations = vendor_sweep_support.expectations()
  assert list.length(expectations) == 315 as "315 rows"
  list.each(expectations, fn(expected) {
    let assert Ok(price) =
      list.find(fact, fn(price) { price.item2_id == expected.item2_id })
      as "the fact prices the row's item"
    assert expected.buy_due == price.buy * expected.lot
      as { "the buy of item " <> int.to_string(expected.item2_id) }
    assert expected.sell_due == price.sell * expected.lot
      as { "the sale of item " <> int.to_string(expected.item2_id) }
  })
  let assert Ok(bandage) =
    list.find(expectations, fn(expected) { expected.item2_id == 20_791 })
  assert #(bandage.lot, bandage.buy_due, bandage.sell_due) == #(5, 65, 5)
    as "a lot of 20791 is 5 items: 5 x 13 and 5 x 1"
  let assert Ok(deprecated) =
    list.find(expectations, fn(expected) {
      expected.item2_id == deprecated_item
    })
  assert deprecated.sell_due == 0
    as "12078 is not offered and has no sell price"
}

/// An item outside those the client's prices are known for is no silent 0: the load names it.
pub fn expect_an_item_without_a_client_price_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let priced = list.map(expect.client_prices, fn(price) { price.item2_id })
  let assert Ok(other) =
    list.find(item2.all(client_tables.shared()), fn(row) {
      !list.contains(priced, item2.id(row).value)
    })
    as "the client holds an item outside the table"
  let item = item2.id(other).value
  assert expect.of_rows(
      tables: client_tables.shared(),
      vendors: [
        VendorRow(
          creature_id: 28_739,
          buy_multiplier: 1.0,
          sell_multiplier: 1.0,
        ),
      ],
      rows: [ItemRow(creature_id: 28_739, position: 1, item_id: item)],
    )
    == Error(expect.NoPrice(item2_id: item))
    as "an item the table lacks is named"
}

/// The prices are the client's at multiplier 1.0, so a vendor whose buy or sell multiplier is
/// another, or a vendor row that is missing, fails the load.
pub fn expect_a_vendor_with_a_multiplier_other_than_one_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let rows = [ItemRow(creature_id: 28_739, position: 1, item_id: 14_838)]
  let load = fn(vendors) {
    expect.of_rows(tables: client_tables.shared(), vendors:, rows:)
  }
  assert load([
      VendorRow(creature_id: 28_739, buy_multiplier: 1.5, sell_multiplier: 1.0),
    ])
    == Error(expect.Multiplier(creature_id: 28_739, buy: 1.5, sell: 1.0))
    as "a buy multiplier of 1.5"
  assert load([
      VendorRow(creature_id: 28_739, buy_multiplier: 1.0, sell_multiplier: 0.5),
    ])
    == Error(expect.Multiplier(creature_id: 28_739, buy: 1.0, sell: 0.5))
    as "a sell multiplier of 0.5"
  assert load([]) == Error(expect.NoRow(table: "vendor", id: 28_739))
    as "a vendor with no row"
}
