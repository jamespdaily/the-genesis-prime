//// The item store's catalog: what the store sells and how the client is sent it. The rows of
//// the three store content tables are checked against the client's tables (`select`), the
//// offers the server cannot hand over are left out, and the rest are held as the records of
//// messages 0x988 and 0x98B, so that a request only sets the end times and encodes
//// (genesis_prime/character/item_store/item_store).
////
//// ```
//// rows ─▶ select(…, tables) ─▶ refusals (the start stops)
////                           └▶ Catalog: categories, tiles cut into parts, what was left out
//// ```
////
//// - **The check** refuses, naming the row: a category that is not under the root (26) or
////   under a top category, since the client shows no third level
////   (`opcode.0x98b.categories`); a tile in an unknown category; a StoreDisplayInfo or
////   AccountItem id the client's tables lack; an offer with no thing; a price under 1 or
////   over `largest_price`, a list price under its price, or a price under its list price with
////   no percentage off; a text or number that does not fit the client's layout; and a tile that, with its offers, does not fit one part.
//// - **An offer is listed** only when `account_inventory.grant_of` gives a grant for every
////   thing in it. A tile with no listed offer is not sent.
//// - **A part is at most `part_bytes`** bytes: each frame is one write, and a write that
////   waits over the send deadline closes the connection.

import genesis_prime/character/account_inventory
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream.{type Writer}
import genesis_prime/data/message/float32
import genesis_prime/data/message/store_category.{
  type StoreCategory, StoreCategory,
}
import genesis_prime/data/message/store_offer.{type StoreOffer, StoreOffer}
import genesis_prime/data/message/store_offer_group.{
  type StoreOfferGroup, StoreOfferGroup,
}
import genesis_prime/data/message/store_offer_item.{StoreOfferItem}
import genesis_prime/data/message/store_offer_price.{
  type StoreOfferPrice, StoreOfferPrice,
}
import genesis_prime/data/table/account_item
import genesis_prime/data/table/id.{AccountItemId, StoreDisplayInfoId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/store_display_info
import gleam/bit_array
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// The most bytes the body of one 0x98B holds.
const part_bytes = 16_000

/// The bytes of a part's count of tiles.
const count_bytes = 4

/// The category the client's navigation hangs from (`opcode.0x98b.categories`).
const root_category = 26

/// The largest price: 2^24, the last whole number up to which the 32-bit float the client
/// is sent holds every whole number.
const largest_price = 16_777_216

/// The AccountCurrencyType ids of OmniBits and Protobucks. The premium list price is
/// Protobucks and the other one OmniBits (`0x14044e0d0.prices`).
const omnibit = 6

const protobuck = 11

/// The discount type of a running sale, a percentage, the one type the store window writes as
/// "% off" (`StorefrontLib.CodeEnumStoreDiscountType`), and the FILETIME the sale started:
/// 2017-01-01, since the list holds no time for a sale.
const sale_type = 2

const sale_start = 131_277_024_000_000_000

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
/// in percent. The price and list price are `None` when the offer is not sold for that
/// currency.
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
  rows rows: Rows,
  tables tables: table_store.Tables,
) -> Result(Catalog, List(Refusal)) {
  let refused =
    list.flatten([
      category_refusals(rows: rows.categories),
      group_refusals(rows:, tables:),
      offer_refusals(rows: rows.offers, tables:),
    ])
  use <- bool.guard(when: refused != [], return: Error(refused))
  let left_out = list.filter_map(rows.offers, unheld(offer: _, tables:))
  let gone = set.from_list(list.map(left_out, fn(one) { one.offer_id }))
  let listed =
    list.filter(rows.offers, fn(offer) { !set.contains(gone, offer.offer_id) })
  use parts <- result.map(parted(tiles: tiles(groups: rows.groups, listed:)))
  Catalog(
    categories: list.map(rows.categories, category_record),
    parts:,
    listed: list.length(listed),
    left_out:,
  )
}

/// What the start's log says of the catalog.
pub fn coverage(catalog catalog: Catalog) -> String {
  "item store catalog: "
  <> int.to_string(catalog.listed)
  <> " offers listed, "
  <> int.to_string(list.length(catalog.left_out))
  <> " left out because the server cannot hand over what they hold"
}

pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Item store",
      missing: "an offer that holds anything the server cannot hand over is not listed (account_inventory.grant_of); the start's log counts them",
    ),
    gap.Entry(
      area: "Item store",
      missing: "the prices are a contributor's report of retail recordings that are not published, so they are not checked against any recording",
    ),
  ]
}

fn category_record(row: CategoryRow) -> StoreCategory {
  StoreCategory(
    name: row.name,
    description: row.description,
    category_id: row.category_id,
    parent_id: row.parent_id,
    position: row.position,
    displayable: case row.visible {
      True -> 1
      False -> 0
    },
  )
}

/// The bytes the writes take on the wire, or `Error(Nil)` when a value does not fit its
/// field.
fn bytes_of(write: fn(Writer) -> Writer) -> Result(Int, Nil) {
  bit_stream.new_writer()
  |> write
  |> bit_stream.finish
  |> result.map(bit_array.byte_size)
  |> result.replace_error(Nil)
}

fn category_refusals(rows rows: List(CategoryRow)) -> List(Refusal) {
  let top =
    rows
    |> list.filter(fn(row) { row.parent_id == root_category })
    |> list.map(fn(row) { row.category_id })
    |> set.from_list
  refusal.of_rows(
    table: "store_category",
    rows:,
    id_of: fn(row) { row.category_id },
    rule: fn(row) {
      let shown =
        row.parent_id == root_category || set.contains(top, row.parent_id)
      let sent = bytes_of(store_category.write(_, category_record(row)))
      case shown, sent {
        False, _ ->
          Ok(
            "its parent is neither the root (26) nor a category under the root",
          )
        True, Error(Nil) ->
          Ok("a text or number of it does not fit the message")
        True, Ok(_) -> Error(Nil)
      }
    },
  )
}

fn group_refusals(
  rows rows: Rows,
  tables tables: table_store.Tables,
) -> List(Refusal) {
  let known =
    set.from_list(list.map(rows.categories, fn(row) { row.category_id }))
  refusal.of_rows(
    table: "store_group",
    rows: rows.groups,
    id_of: fn(row) { row.group_id },
    rule: fn(row) {
      let display =
        row.display_info_id == 0
        || result.is_ok(store_display_info.get(
          tables:,
          id: StoreDisplayInfoId(row.display_info_id),
        ))
      case list.all(row.category_ids, set.contains(known, _)), display {
        False, _ -> Ok("it names a category that has no row")
        True, False ->
          Ok("its StoreDisplayInfo id has no row in the client's table")
        True, True -> Error(Nil)
      }
    },
  )
}

fn offer_refusals(
  rows rows: List(OfferRow),
  tables tables: table_store.Tables,
) -> List(Refusal) {
  refusal.of_rows(
    table: "store_offer",
    rows:,
    id_of: fn(row) { row.offer_id },
    rule: fn(row) {
      thing_refusal(offer: row, tables:)
      |> result.lazy_or(fn() { cost_refusal(row.omnibits) })
      |> result.lazy_or(fn() { cost_refusal(row.protobucks) })
    },
  )
}

/// The rule the offer's things break, or `Error(Nil)`.
fn thing_refusal(
  offer offer: OfferRow,
  tables tables: table_store.Tables,
) -> Result(String, Nil) {
  let counted =
    offer.account_item_ids != []
    && list.length(offer.account_item_ids) == list.length(offer.counts)
    && list.all(offer.counts, fn(count) { count >= 1 })
  let known =
    list.all(offer.account_item_ids, fn(id) {
      result.is_ok(account_item.get(tables:, id: AccountItemId(id)))
    })
  case counted, known {
    False, _ -> Ok("it holds no thing, or a thing with no count")
    True, False -> Ok("an AccountItem id has no row in the client's table")
    True, True -> Error(Nil)
  }
}

/// The rule one currency's price breaks, or `Error(Nil)`.
fn cost_refusal(cost: CostRow) -> Result(String, Nil) {
  case cost.price, cost.list, cost.off {
    None, None, _ -> Error(Nil)
    Some(price), Some(list_price), off
      if price >= 1 && price <= list_price && list_price <= largest_price
    ->
      case price < list_price, off {
        False, _ -> Error(Nil)
        True, Some(percent) if percent >. 0.0 && percent <=. 100.0 -> Error(Nil)
        True, _ -> Ok("a price is under its list price with no percentage off")
      }
    _, _, _ ->
      Ok("a price is not from 1 to 16777216 with a list price at or above it")
  }
}

/// The offer as left out, or `Error(Nil)` when every thing in it can be handed over.
fn unheld(
  offer offer: OfferRow,
  tables tables: table_store.Tables,
) -> Result(LeftOut, Nil) {
  list.find_map(offer.account_item_ids, fn(id) {
    use row <- result.try(account_item.get(tables:, id: AccountItemId(id)))
    case account_inventory.grant_of(tables:, row:) {
      Ok(_) -> Error(Nil)
      Error(why) ->
        Ok(LeftOut(offer_id: offer.offer_id, account_item_id: id, why:))
    }
  })
}

/// The tile of each group that has a listed offer, in the groups' order, its offers by id.
fn tiles(
  groups groups: List(GroupRow),
  listed listed: List(OfferRow),
) -> List(StoreOfferGroup) {
  let of_group = list.group(listed, fn(offer) { offer.group_id })
  list.filter_map(groups, fn(group) {
    use offers <- result.map(dict.get(of_group, group.group_id))
    StoreOfferGroup(
      group_id: group.group_id,
      display_flags: group.display_flags,
      name: group.name,
      description: group.description,
      display_info_id: group.display_info_id,
      offers: offers
        |> list.sort(fn(one, other) {
          int.compare(one.offer_id, other.offer_id)
        })
        |> list.map(offer_record),
      category_ids: group.category_ids,
      category_positions: group.positions,
    )
  })
}

fn offer_record(offer: OfferRow) -> StoreOffer {
  let list_price = fn(cost: CostRow) {
    float32.to_bits(int.to_float(option.unwrap(cost.list, 0)))
  }
  StoreOffer(
    offer_id: offer.offer_id,
    name: offer.name,
    description: offer.description,
    premium_list_price: list_price(offer.protobucks),
    alternative_list_price: list_price(offer.omnibits),
    field_6: offer.display_flags,
    end_time: 0,
    required_tier: 0,
    prices: list.filter_map(
      [#(omnibit, offer.omnibits), #(protobuck, offer.protobucks)],
      fn(one) { price_record(currency: one.0, cost: one.1) },
    ),
    items: list.map(list.zip(offer.account_item_ids, offer.counts), fn(thing) {
      StoreOfferItem(account_item_id: thing.0, count: thing.1)
    }),
  )
}

/// The price in one currency, or `Error(Nil)` when the offer is not sold for it. A price
/// under its list price is a running discount.
fn price_record(
  currency currency: Int,
  cost cost: CostRow,
) -> Result(StoreOfferPrice, Nil) {
  use price <- result.map(option.to_result(cost.price, Nil))
  let discounted = option.unwrap(cost.list, price) > price
  let #(discount_type, discount, start_time) = case discounted {
    True -> #(sale_type, option.unwrap(cost.off, 0.0), sale_start)
    False -> #(0, 0.0, 0)
  }
  StoreOfferPrice(
    account_currency_type_id: currency,
    price: float32.to_bits(int.to_float(price)),
    discount_type:,
    discount: float32.to_bits(discount),
    start_time:,
    end_time: 0,
  )
}

/// The tiles cut into parts whose bodies are at most `part_bytes`, in order, or the tiles
/// that fit no part.
fn parted(
  tiles tiles: List(StoreOfferGroup),
) -> Result(List(List(StoreOfferGroup)), List(Refusal)) {
  let sized =
    list.map(tiles, fn(tile) {
      #(tile, bytes_of(store_offer_group.write(_, tile)))
    })
  let refused =
    refusal.of_rows(
      table: "store_group",
      rows: sized,
      id_of: fn(one) { { one.0 }.group_id },
      rule: fn(one) {
        case one.1 {
          Ok(bytes) if bytes + count_bytes <= part_bytes -> Error(Nil)
          Ok(_) -> Ok("with its offers it does not fit one message part")
          Error(Nil) ->
            Ok("a text or number of it or its offers does not fit the message")
        }
      },
    )
  use <- bool.guard(when: refused != [], return: Error(refused))
  // A tile's bytes are counted whole, so a part's body is at most their sum.
  let #(done, last, _) =
    list.fold(sized, #([], [], count_bytes), fn(cut, one) {
      let #(done, part, size) = cut
      let #(tile, bytes) = one
      let bytes = result.unwrap(bytes, 0)
      case part != [] && size + bytes > part_bytes {
        True -> #([list.reverse(part), ..done], [tile], count_bytes + bytes)
        False -> #(done, [tile, ..part], size + bytes)
      }
    })
  Ok(case last {
    [] -> []
    _ -> list.reverse([list.reverse(last), ..done])
  })
}
