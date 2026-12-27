//// The creatures that sell, and what each sells: a creature of the `vendor` table
//// shows the client its bag icon (create flag 4) and answers a right-click with its
//// stock (genesis_prime/character/interaction). The client's tables hold no stock, so the
//// stock is the content table `vendor_item`, a retail record that `tools/import_retail_vendors`
//// writes (genesis_prime/root/content/vendor).
////
//// ```
//// content.load: vendor rows, item rows ─▶ select(…, tables) ─▶ Vendors | refusals (the load stops)
//// a spawn is built                      ─▶ in its vendor creature set     ─▶ create flag 4
//// a right-click (0x7ea kind 0x31)       ─▶ get(vendors, creature)        ─▶ 0x90b with the stock
//// ```
////
//// - **An item's place in the window** is its `position` in the table: the unique id the
////   client names the item by when it buys.
//// - **An item's price** is its buy price (genesis_prime/character/vendor/item_price) times the vendor's
////   buy multiplier, cut to a whole credit, the price the client's window shows; a price in
////   another currency and an additive's are not multiplied. The load computes it once and the
////   stock holds it.
//// - **What happens at each failure point:**
////
//// | Point | What happens |
//// |---|---|
//// | a vendor row names a Creature2 the client's table lacks | the load stops, naming `vendor` and the row |
//// | an item row names an Item2 the client's table lacks | the load stops, naming `vendor_item` and the row |
//// | an item row names a creature with no vendor row | the load stops, naming `vendor_item` and the row |
//// | an item row's Item2 is deprecated (flags 0x4000, `item_property.is_proxy`) | the row is left out of the stock, and the coverage line counts it |
//// | an item row's Item2 holds a buy lot (buyFromVendorStackCount) of 0 | the load stops, naming `vendor_item` and the row |
//// | an item row's Item2 has no price (two currencies, currency type 15, a missing row of its price) | the load stops, naming `vendor_item` and the row (genesis_prime/character/vendor/item_price) |
//// | a creature stocks more items than one 0x90B carries inside a wrapper (`stock_cap`) | the load stops, naming `vendor_item` and the creature |

import genesis_prime/character/vendor/item_price
import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId, RowName}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/vendor_item.{type VendorItem, VendorItem}
import genesis_prime/data/message/vendor_items.{VendorItems}
import genesis_prime/data/message/vendor_price_slot.{VendorPriceSlot}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, type Item2Id, Creature2Id, Item2Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/shared/item/item_property
import gleam/bit_array
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// One row of the vendor table as the load reads it.
pub type VendorRow {
  VendorRow(creature_id: Int, buy_multiplier: Float, sell_multiplier: Float)
}

/// One row of the vendor_item table as the load reads it.
pub type ItemRow {
  ItemRow(creature_id: Int, position: Int, item_id: Int)
}

/// One item a vendor sells: its place in the window, its Item2 row and its price with its
/// currency, as the client's window shows it (genesis_prime/character/vendor/item_price).
pub type Stocked {
  Stocked(position: Int, item_id: Item2Id, price: item_price.Price)
}

/// What a vendor sells, in position order, and the multipliers it sends.
pub type Vendor {
  Vendor(buy_multiplier: Float, sell_multiplier: Float, items: List(Stocked))
}

/// The vendor window a player has open: the unit it was opened on and what that unit sells.
pub type Opened {
  Opened(unit_id: Int, vendor: Vendor)
}

/// The vendors by their creature.
pub opaque type Vendors {
  Vendors(by_creature: Dict(Creature2Id, Vendor))
}

/// No creature is a vendor.
pub fn none() -> Vendors {
  Vendors(by_creature: dict.new())
}

/// The vendors of the rows over the client's tables, or every refusal: a vendor whose
/// Creature2 row the tables lack, an item whose Item2 row they lack, and an item of a
/// creature that has no vendor row, and a stock of more than `stock_cap` items. A row whose
/// item is deprecated is left out; a vendor left with no stock stays a vendor with an empty
/// window.
pub fn select(
  vendors vendors: List(VendorRow),
  items items: List(ItemRow),
  tables tables: table_store.Tables,
) -> Result(Vendors, List(Refusal)) {
  let vendor_refusals =
    list.filter_map(vendors, fn(row) {
      case creature2.get(tables:, id: Creature2Id(row.creature_id)) {
        Ok(_) -> Error(Nil)
        Error(Nil) ->
          Ok(Refusal(
            table: "vendor",
            row: RowId(row.creature_id),
            rule: "Creature2 "
              <> int.to_string(row.creature_id)
              <> " has no row in the client's table",
          ))
      }
    })
  let known = set.from_list(list.map(vendors, fn(row) { row.creature_id }))
  let #(priced, item_refusals) =
    result.partition(
      list.map(items, fn(row) {
        let refused = fn(rule) {
          Refusal(
            table: "vendor_item",
            row: RowName(
              int.to_string(row.creature_id)
              <> "/"
              <> int.to_string(row.position),
            ),
            rule:,
          )
        }
        case set.contains(known, row.creature_id) {
          False ->
            Error(refused(
              "creature "
              <> int.to_string(row.creature_id)
              <> " has no row in the vendor table",
            ))
          True ->
            check_item(tables:, item_id: row.item_id)
            |> result.map(option.map(_, fn(price) { #(row, price) }))
            |> result.map_error(fn(refusal) {
              refused(describe_refusal(refusal:))
            })
        }
      }),
    )
  let priced =
    list.group(option.values(priced), fn(entry) { { entry.0 }.creature_id })
  let stocks =
    list.map(vendors, fn(row) {
      let own = result.unwrap(dict.get(priced, row.creature_id), [])
      #(row, stock_of(own, row))
    })
  let cap = stock_cap()
  let crowded =
    list.filter_map(stocks, fn(stock) {
      let #(row, items) = stock
      let count = list.length(items)
      case count > cap {
        False -> Error(Nil)
        True ->
          Ok(Refusal(
            table: "vendor_item",
            row: RowId(row.creature_id),
            rule: "creature "
              <> int.to_string(row.creature_id)
              <> " stocks "
              <> int.to_string(count)
              <> " items, over the "
              <> int.to_string(cap)
              <> " that one vendor window's message carries inside a wrapper (opcode.0x90b)",
          ))
      }
    })
  let refusals = list.flatten([vendor_refusals, item_refusals, crowded])
  use <- bool.guard(when: refusals != [], return: Error(refusals))
  Ok(
    Vendors(
      by_creature: dict.from_list(
        list.map(stocks, fn(stock) {
          let #(row, items) = stock
          #(
            Creature2Id(row.creature_id),
            Vendor(
              buy_multiplier: row.buy_multiplier,
              sell_multiplier: row.sell_multiplier,
              items:,
            ),
          )
        }),
      ),
    ),
  )
}

/// What a vendor charges for one item before its buy multiplier, and whether the item is an
/// additive, whose price the multiplier does not change (`0x14041bf80`).
pub type BuyPrice {
  BuyPrice(base: item_price.Price, additive: Bool)
}

/// Why a vendor's stock cannot take an item.
pub type ItemRefusal {
  /// The client's Item2 table holds no row of the id.
  NoItemRow(item_id: Int)
  /// The row sells a lot of 0, which would sell no items.
  NoBuyLot(item_id: Int)
  /// The item has no price.
  NoPrice(error: item_price.PriceError)
}

/// What the load does with one item a vendor lists: `Some` of its price stocks it, `None`
/// leaves it out as a deprecated item. The load and the vendor import both ask here,
/// so both decide one item the same way.
pub fn check_item(
  tables tables: table_store.Tables,
  item_id item_id: Int,
) -> Result(Option(BuyPrice), ItemRefusal) {
  use item <- result.try(
    item2.get(tables:, id: Item2Id(item_id))
    |> result.replace_error(NoItemRow(item_id:)),
  )
  case item_property.is_proxy(item), item.buy_from_vendor_stack_count {
    True, _ -> Ok(None)
    False, 0 -> Error(NoBuyLot(item_id:))
    False, _ ->
      item_price.base(tables:, item2_id: Item2Id(item_id))
      |> result.map(fn(base) {
        Some(BuyPrice(base:, additive: item.tradeskill_additive_id != 0))
      })
      |> result.map_error(NoPrice)
  }
}

/// The sentence for a refused item.
fn describe_refusal(refusal refusal: ItemRefusal) -> String {
  case refusal {
    NoItemRow(item_id:) ->
      "Item2 " <> int.to_string(item_id) <> " has no row in the client's table"
    NoBuyLot(item_id:) ->
      "Item2 "
      <> int.to_string(item_id)
      <> " holds a buy lot of 0, which would sell no items (opcode.0xbe, 0x14047aba0 copies the lot as it stands)"
    NoPrice(error:) -> item_price.describe(error:)
  }
}

/// The item of a 0x90B for one stocked item: named by its position, with price slots of
/// kind 0 so the client computes its price from its own tables.
pub fn listed_item(stocked stocked: Stocked) -> VendorItem {
  let Item2Id(entry_id) = stocked.item_id
  VendorItem(
    unique_id: stocked.position,
    kind: 0,
    entry_id:,
    currency_type_id: 0,
    stock_count: 0,
    prerequisite_id: 0,
    amount: 0,
    tab_id: 0,
    flags: 0,
    field_10: 0,
    field_11: 0,
    price_slot_1: VendorPriceSlot(kind: 0, amount: 0, currency_id: 0),
    price_slot_2: VendorPriceSlot(kind: 0, amount: 0, currency_id: 0),
  )
}

/// The most items one vendor stocks: the most that one 0x90B carries inside a wrapper
/// (`encrypted_frame.largest_inner_body`), whose bits come from the schema's `vendor_item`
/// (`opcode.0x90b`). The server sends a stock as one message with no tabs.
fn stock_cap() -> Int {
  let sample =
    listed_item(Stocked(
      position: 0,
      item_id: Item2Id(0),
      price: item_price.Price(currency_type_id: 0, amount: 0),
    ))
  let listing = fn(count) {
    bit_array.byte_size(bit_stream.must(
      VendorItems(
        unit_id: 0,
        tabs: [],
        items: list.repeat(sample, count),
        buy_multiplier: 0,
        sell_multiplier: 0,
        open: 1,
        full_list: 1,
        refuse: 0,
      ),
      vendor_items.encode,
    ))
  }
  // 8 items are a whole number of bytes, so the bytes they add are one item's bits.
  let empty = listing(0)
  let item_bits = listing(8) - empty
  { encrypted_frame.largest_inner_body() - empty } * 8 / item_bits
}

/// The creature's items in position order, each at the price its vendor's buy multiplier gives
/// its buy price; an additive's price is its buy price (`0x14041bf80`).
fn stock_of(
  priced: List(#(ItemRow, BuyPrice)),
  vendor: VendorRow,
) -> List(Stocked) {
  priced
  |> list.sort(fn(left, right) {
    int.compare({ left.0 }.position, { right.0 }.position)
  })
  |> list.map(fn(entry) {
    let #(row, BuyPrice(base:, additive:)) = entry
    Stocked(
      position: row.position,
      item_id: Item2Id(row.item_id),
      price: case additive {
        True -> base
        False -> item_price.paid(price: base, multiplier: vendor.buy_multiplier)
      },
    )
  })
}

/// Whether the creature is a vendor.
pub fn is_vendor(
  vendors vendors: Vendors,
  creature_id creature_id: Creature2Id,
) -> Bool {
  dict.has_key(vendors.by_creature, creature_id)
}

/// The creature's vendor row and stock, or an error when it is not a vendor.
pub fn get(
  vendors vendors: Vendors,
  creature_id creature_id: Creature2Id,
) -> Result(Vendor, Nil) {
  dict.get(vendors.by_creature, creature_id)
}

/// Every vendor's creature, in id order.
pub fn creatures(vendors vendors: Vendors) -> List(Creature2Id) {
  dict.keys(vendors.by_creature)
  |> list.sort(fn(left, right) {
    let Creature2Id(a) = left
    let Creature2Id(b) = right
    int.compare(a, b)
  })
}
