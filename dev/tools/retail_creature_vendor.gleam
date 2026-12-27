//// Which spawned creature sells what, by the retail record: the rule of the vendor import
//// (`tools/import_retail_vendors`), pure, so the import's database and file work stays apart
//// from its decisions.
////
//// ```
//// spawned creature ─▶ its client name ─▶ the pages of that name with a sells list
////   ─▶ those whose zone holds a spawn (`tools/retail_zone_match`)
////   ─▶ one list among them, and every spawn held by one of them
////        ─▶ Sells: each row the vendor load takes, at its place on the page
////   ─▶ no list ─▶ the client marks it a shop, and it has no window of its own
////                  ─▶ EmptyShop: a window with no items
////             ─▶ otherwise ─▶ Unsold
//// ```
////
//// - **Several different lists are not guessed between.** Pages that sell the same items count
////   as one list, though their order and cost cells differ; the first page by address gives
////   both.
//// - **A row's position** is its place on the page, from 1, so a row the load takes later keeps
////   the other rows' positions.
//// - **The load's own check decides a row** (`vendor.check_item`): a row it would refuse is left
////   out and counted by reason. A deprecated item is written, and the load leaves it out.
//// - **The record says only which currency sold an item,** never its price: its coin prices
////   are from an older price curve than the client's. A row the client prices in credits that
////   the record shows sold for something else is left out.
//// - **A shop is a MiniMapMarker whose Lua name starts `Vendor`,** but for the flight, housing
////   and fortunes markers, whose windows are not a vendor's (the server's guess), and the
////   crafting marker.
//// - **A creature the client marks as a shop and no list covers** opens an empty window, where
////   a player can sell and repair. Creatures marked for crafting get none, the server's guess,
////   until the tradeskill trainers are checked.
//// - **A bank, a realm bank or a mailbox gets no empty window** (activationFlags bits 0x1 and
////   0x10000000, `Creature2.activationFlags.bank`; creation type 12): the client takes a
////   unit's lowest-numbered active interaction kind (0x14047a060), and the vendor's, 49, is
////   below their 66, 67 and 68 (0x140479560), so it would hide their window. One with a
////   retail list still sells it.

import genesis_prime/character/interaction
import genesis_prime/character/vendor/item_price
import genesis_prime/character/vendor/vendor
import genesis_prime/data/gap
import genesis_prime/data/kind/creation_type
import genesis_prime/data/kind/currency_kind
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/jabbithole_vendors.{
  type Cost, type Page, type Row, InCredits, NoCost, OtherCost,
}
import tools/retail_creature_drops.{type Spawned}
import tools/retail_zone_match.{type Geography}

/// What the client's mini map marker says of a creature.
pub type Mark {
  NotAVendor
  /// A marker whose Lua name starts `Vendor`, but for the flight, housing, fortunes and
  /// crafting ones.
  Shop
  /// The `VendorTradeskill` marker.
  Crafting
}

/// A creature of the client's Creature2 table: its id, the text of its name, its mark, and
/// the two columns that say whether a click on it opens a window of its own.
pub type Creature {
  Creature(
    id: Int,
    name: String,
    mark: Mark,
    activation_flags: Int,
    creation_type: creation_type.Kind,
  )
}

/// What the rule reads besides the spawns: the pages with a sells list, every Creature2 row with
/// a name, the client's places and its tables.
pub type Inputs {
  Inputs(
    pages: List(Page),
    creatures: List(Creature),
    geography: Geography,
    tables: store.Tables,
  )
}

/// A row the vendor stocks or, being deprecated, holds without stocking.
pub type Stock {
  Stock(position: Int, item2_id: Int, deprecated: Bool)
}

/// Why a row of a taken list is left out.
pub type RowReason {
  /// The client's row holds a currency price and the flag under which the client reads
  /// currency type 15, which the load does not read.
  CurrencyType15
  /// The client's row names two buy currencies.
  TwoCurrencies
  /// The client prices the item in credits and the record shows something else.
  RecordPricedOtherwise
  /// The client's row sells a lot of 0.
  NoBuyLot
  /// The load has no price for another cause.
  NoPrice
}

/// Why a creature takes no list.
pub type NoList {
  NoPageOfTheName
  NoPageInTheZones
  DifferentLists(urls: List(String))
  SpawnOutsideTheZones
}

/// Why a creature with no list gets no vendor window.
pub type NoWindow {
  /// The client does not mark it a shop.
  NotMarked
  /// The client marks it for crafting.
  CraftingMark
  /// The client marks it a shop, and it has a bank or mail window of its own.
  OwnWindow
}

/// What the rule did with one creature. `taken` of `Sells` is the page its list is taken from,
/// the first by address of the matching pages that hold that list; `same_list` are the others.
pub type Outcome {
  Sells(
    creature_id: Int,
    mark: Mark,
    taken: Page,
    same_list: List(Page),
    stock: List(Stock),
    left_out: List(RowReason),
  )
  EmptyShop(creature_id: Int, why: NoList)
  Unsold(creature_id: Int, because: NoWindow, why: NoList)
}

/// Why the rule refuses the run.
pub type Refusal {
  /// A row of a list a creature takes names an item the client's table lacks.
  UnknownItem(item2_id: Int, url: String)
}

/// How the pages with a sells list stood.
pub type PageCounts {
  PageCounts(
    used: Int,
    no_creature_of_the_name: Int,
    no_spawn_of_the_name: Int,
    different_lists: Int,
    spawns_outside_the_zone: Int,
  )
}

/// How the creatures and the rows of their lists stood.
pub type Counts {
  Counts(
    with_a_list: Int,
    with_a_list_marked: Int,
    sell_something: Int,
    largest_stock: Int,
    empty_shops: Int,
    crafting_without_a_list: Int,
    own_window_without_a_list: Int,
    stocked: Int,
    deprecated: Int,
    currency_type_15: Int,
    two_currencies: Int,
    record_priced_otherwise: Int,
    no_buy_lot: Int,
    no_price: Int,
  )
}

/// The mark of a MiniMapMarker row's Lua name.
pub fn mark_of(lua_name lua_name: String) -> Mark {
  case lua_name {
    "VendorTradeskill" -> Crafting
    "VendorFlight" | "VendorHousing" | "VendorFortune" -> NotAVendor
    "Vendor" <> _ -> Shop
    _ -> NotAVendor
  }
}

/// The outcome for each creature with a spawn and a Creature2 row, in creature id order.
pub fn plan(
  inputs inputs: Inputs,
  spawned spawned: List(Spawned),
) -> Result(List(Outcome), Refusal) {
  let spawns_of = list.group(spawned, fn(row) { row.creature_id })
  let pages_by_name = list.group(inputs.pages, fn(page) { page.name })
  inputs.creatures
  |> list.filter(fn(creature) { dict.has_key(spawns_of, creature.id) })
  |> list.sort(fn(first, second) { int.compare(first.id, second.id) })
  |> list.try_map(fn(creature) {
    let spawns = result.unwrap(dict.get(spawns_of, creature.id), [])
    let named =
      dict.get(pages_by_name, retail_zone_match.plain_name(text: creature.name))
      |> result.unwrap([])
    outcome_of(inputs:, creature:, spawns:, named:)
  })
}

fn outcome_of(
  inputs inputs: Inputs,
  creature creature: Creature,
  spawns spawns: List(Spawned),
  named named: List(Page),
) -> Result(Outcome, Refusal) {
  let holds = fn(page: Page, spawn: Spawned) {
    retail_zone_match.holds(
      geography: inputs.geography,
      map_zone: page.zone,
      world_id: spawn.world_id,
      area_id: spawn.area_id,
    )
  }
  let matching =
    list.filter(named, fn(page) { list.any(spawns, holds(page, _)) })
    |> list.sort(fn(first, second) { string.compare(first.url, second.url) })
  let no_list = fn(why) {
    let unsold = fn(because) {
      Unsold(creature_id: creature.id, because:, why:)
    }
    Ok(case creature.mark {
      Shop ->
        case has_own_window(creature:) {
          True -> unsold(OwnWindow)
          False -> EmptyShop(creature_id: creature.id, why:)
        }
      NotAVendor -> unsold(NotMarked)
      Crafting -> unsold(CraftingMark)
    })
  }
  let lists = list.map(matching, items_of) |> list.unique
  case matching, lists {
    [], _ ->
      case named {
        [] -> no_list(NoPageOfTheName)
        [_, ..] -> no_list(NoPageInTheZones)
      }
    [first, ..others], [_] -> {
      let every_spawn_held =
        list.all(spawns, fn(spawn) { list.any(matching, holds(_, spawn)) })
      case every_spawn_held {
        False -> no_list(SpawnOutsideTheZones)
        True -> sells(inputs:, creature:, taken: first, same_list: others)
      }
    }
    _, _ ->
      no_list(DifferentLists(urls: list.map(matching, fn(page) { page.url })))
  }
}

/// Whether a click on the creature opens its bank or its mail.
fn has_own_window(creature creature: Creature) -> Bool {
  let banks = int.bitwise_or(interaction.bank_flag, interaction.realm_bank_flag)
  int.bitwise_and(creature.activation_flags, banks) != 0
  || creature.creation_type == creation_type.Mailbox
}

/// The items a page sells, in item order: what two lists are compared by.
fn items_of(page: Page) -> List(Int) {
  list.map(page.rows, fn(row) { row.item2_id }) |> list.sort(int.compare)
}

/// The creature's list, each row at its place on the page: stocked or left out.
fn sells(
  inputs inputs: Inputs,
  creature creature: Creature,
  taken taken: Page,
  same_list same_list: List(Page),
) -> Result(Outcome, Refusal) {
  use checked <- result.map(
    list.index_map(taken.rows, fn(row, index) {
      check_row(
        tables: inputs.tables,
        position: index + 1,
        row:,
        url: taken.url,
      )
    })
    |> result.all,
  )
  let #(stock, left_out) = result.partition(checked)
  Sells(
    creature_id: creature.id,
    mark: creature.mark,
    taken:,
    same_list:,
    stock: list.reverse(stock),
    left_out: list.reverse(left_out),
  )
}

/// The row the import writes, or why it is left out; an item the client lacks refuses the run.
fn check_row(
  tables tables: store.Tables,
  position position: Int,
  row row: Row,
  url url: String,
) -> Result(Result(Stock, RowReason), Refusal) {
  let item2_id = row.item2_id
  let lacked = UnknownItem(item2_id:, url:)
  use item <- result.try(
    item2.get(tables:, id: Item2Id(item2_id)) |> result.replace_error(lacked),
  )
  let stock = fn(deprecated) { Ok(Stock(position:, item2_id:, deprecated:)) }
  case vendor.check_item(tables:, item_id: item2_id) {
    Error(vendor.NoItemRow(..)) -> Error(lacked)
    Error(vendor.NoBuyLot(..)) -> Ok(Error(NoBuyLot))
    Error(vendor.NoPrice(error: item_price.TwoBuyCurrencies(..))) ->
      Ok(Error(TwoCurrencies))
    Error(vendor.NoPrice(error: item_price.CurrencyType15(..))) ->
      Ok(Error(CurrencyType15))
    Error(vendor.NoPrice(error: item_price.MissingRow(..)))
    | Error(vendor.NoPrice(error: item_price.TwoSellCurrencies(..)))
    | Error(vendor.NoPrice(error: item_price.OtherCurrency(..)))
    | Error(vendor.NoPrice(error: item_price.NoCurveValue(..))) ->
      Ok(Error(NoPrice))
    // a deprecated item has no price to disagree with
    Ok(None) -> Ok(stock(True))
    Ok(Some(_)) ->
      Ok(case priced_otherwise(item:, cost: row.cost) {
        True -> Error(RecordPricedOtherwise)
        False -> stock(False)
      })
  }
}

/// Whether the record's cost cell disagrees with the client's price of the item row: the row
/// names no buy currency, so the client prices it in credits, and the record shows something
/// else. A row that names a currency is priced in it, which the record's cell may well show.
pub fn priced_otherwise(item item: item2.Item2, cost cost: Cost) -> Bool {
  case cost {
    OtherCost -> currencies_named(item:) == 0
    InCredits | NoCost -> False
  }
}

/// How many of the row's two buy columns name a currency.
fn currencies_named(item item: item2.Item2) -> Int {
  [item.currency_type_id0, item.currency_type_id1]
  |> list.count(fn(number) {
    currency_kind.names_a_currency(currency_kind.kind_of(number:))
  })
}

/// How each page with a sells list stood: taken by a creature, or why by none.
pub fn page_counts(
  inputs inputs: Inputs,
  outcomes outcomes: List(Outcome),
) -> PageCounts {
  let used =
    list.flat_map(outcomes, fn(outcome) {
      case outcome {
        Sells(taken:, same_list:, ..) ->
          list.map([taken, ..same_list], fn(page) { page.url })
        EmptyShop(..) | Unsold(..) -> []
      }
    })
    |> set.from_list
  let different =
    list.flat_map(outcomes, fn(outcome) {
      case outcome {
        EmptyShop(why: DifferentLists(urls:), ..)
        | Unsold(why: DifferentLists(urls:), ..) -> urls
        Sells(..) | EmptyShop(..) | Unsold(..) -> []
      }
    })
    |> set.from_list
  // `plan` gives an outcome for each creature with a spawn and a Creature2 row
  let with_spawns =
    set.from_list(list.map(outcomes, fn(outcome) { outcome.creature_id }))
  let names = names_of(inputs.creatures)
  let spawned_names =
    names_of(
      list.filter(inputs.creatures, fn(creature) {
        set.contains(with_spawns, creature.id)
      }),
    )
  list.fold(inputs.pages, PageCounts(0, 0, 0, 0, 0), fn(counts, page) {
    case
      set.contains(used, page.url),
      set.contains(names, page.name),
      set.contains(spawned_names, page.name),
      set.contains(different, page.url)
    {
      True, _, _, _ -> PageCounts(..counts, used: counts.used + 1)
      False, False, _, _ ->
        PageCounts(
          ..counts,
          no_creature_of_the_name: counts.no_creature_of_the_name + 1,
        )
      False, True, False, _ ->
        PageCounts(
          ..counts,
          no_spawn_of_the_name: counts.no_spawn_of_the_name + 1,
        )
      False, True, True, True ->
        PageCounts(..counts, different_lists: counts.different_lists + 1)
      False, True, True, False ->
        PageCounts(
          ..counts,
          spawns_outside_the_zone: counts.spawns_outside_the_zone + 1,
        )
    }
  })
}

fn names_of(creatures: List(Creature)) -> Set(String) {
  list.map(creatures, fn(creature) {
    retail_zone_match.plain_name(text: creature.name)
  })
  |> set.from_list
}

/// How the creatures and the rows of their lists stood.
pub fn counts(outcomes outcomes: List(Outcome)) -> Counts {
  let lists =
    list.filter_map(outcomes, fn(outcome) {
      case outcome {
        Sells(mark:, stock:, left_out:, ..) -> Ok(#(mark, stock, left_out))
        EmptyShop(..) | Unsold(..) -> Error(Nil)
      }
    })
  let rows = list.flat_map(lists, fn(taken) { taken.1 })
  let left_out = list.flat_map(lists, fn(taken) { taken.2 })
  let sold =
    list.map(lists, fn(taken) {
      list.count(taken.1, fn(row) { !row.deprecated })
    })
  let stocked = int.sum(sold)
  let reason = fn(wanted) {
    list.count(left_out, fn(found) { found == wanted })
  }
  Counts(
    with_a_list: list.length(lists),
    with_a_list_marked: list.count(lists, fn(taken) { taken.0 != NotAVendor }),
    sell_something: list.count(sold, fn(count) { count > 0 }),
    largest_stock: list.fold(sold, 0, int.max),
    empty_shops: list.count(outcomes, fn(outcome) {
      case outcome {
        EmptyShop(..) -> True
        Sells(..) | Unsold(..) -> False
      }
    }),
    crafting_without_a_list: list.count(outcomes, fn(outcome) {
      case outcome {
        Unsold(because: CraftingMark, ..) -> True
        Sells(..) | EmptyShop(..) | Unsold(..) -> False
      }
    }),
    own_window_without_a_list: list.count(outcomes, fn(outcome) {
      case outcome {
        Unsold(because: OwnWindow, ..) -> True
        Sells(..) | EmptyShop(..) | Unsold(..) -> False
      }
    }),
    stocked:,
    deprecated: list.length(rows) - stocked,
    currency_type_15: reason(CurrencyType15),
    two_currencies: reason(TwoCurrencies),
    record_priced_otherwise: reason(RecordPricedOtherwise),
    no_buy_lot: reason(NoBuyLot),
    no_price: reason(NoPrice),
  )
}

/// The `--list` line of each creature that takes a list or that the client marks as a vendor:
/// the creature and what it got, with the page and its capture stamp, or why nothing.
pub fn lines(
  outcomes outcomes: List(Outcome),
  names names: Dict(Int, String),
) -> List(String) {
  list.filter_map(outcomes, fn(outcome) {
    let line = fn(text) {
      "creature "
      <> int.to_string(outcome.creature_id)
      <> " "
      <> result.unwrap(dict.get(names, outcome.creature_id), "?")
      <> ": "
      <> text
    }
    case outcome {
      Sells(taken:, stock:, left_out:, ..) ->
        Ok(line(
          int.to_string(list.length(stock))
          <> " rows of "
          <> taken.url
          <> " (captured "
          <> taken.captured
          <> "), "
          <> int.to_string(list.length(left_out))
          <> " left out",
        ))
      EmptyShop(why:, ..) -> Ok(line("an empty window: " <> describe(why:)))
      Unsold(because: NotMarked, ..) -> Error(Nil)
      Unsold(because: CraftingMark, why:, ..) ->
        Ok(line("no window: " <> describe(why:)))
      Unsold(because: OwnWindow, why:, ..) ->
        Ok(line("no vendor window, its bank or mail stays: " <> describe(why:)))
    }
  })
}

fn describe(why why: NoList) -> String {
  case why {
    NoPageOfTheName -> "no page with a sells list has the creature's name"
    NoPageInTheZones ->
      "no page of that name has a spawn of the creature in its zone"
    DifferentLists(urls:) ->
      "matching pages hold different lists: " <> string.join(urls, " and ")
    SpawnOutsideTheZones ->
      "a spawn of the creature stands outside the pages' zones"
  }
}

/// What the import leaves out of the vendors' stock.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Vendor stock",
      missing: "an item the client prices in credits that retail sold for another currency or an item: that vendor does not stock it",
    ),
    gap.Entry(
      area: "Vendor stock",
      missing: "the stock of a creature the client marks as a shop that the retail record has no list for: its window opens empty",
    ),
    gap.Entry(
      area: "Vendor stock",
      missing: "a window for a creature the client marks as a flight, housing or fortunes vendor that the retail record has no list for",
    ),
    gap.Entry(
      area: "Vendor stock",
      missing: "the stock of a creature the client marks for crafting that the retail record has no list for: it has no vendor window",
    ),
  ]
}
