//// Which spawned creature sells what, by the retail record: the rule of the vendor import
//// (`tools/import_retail_vendors`), pure, so the import's database and file work stays apart
//// from its decisions.
////
//// ```
//// spawned creature ─▶ its client name ─▶ the pages of that name with a Sells tab
////   ─▶ those whose zone holds a spawn (`tools/retail_zone_match`)
////   ─▶ one list among them, and every spawn held by one of them
////        ─▶ Sells: each row the vendor load takes, at its place on the page
////   ─▶ no list ─▶ the client marks it a shop ─▶ EmptyShop: a window with no items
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

import genesis_prime/character/vendor/item_price
import genesis_prime/character/vendor/vendor
import genesis_prime/data/gap
import genesis_prime/data/kind/currency_kind
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store
import genesis_prime/unit/sight/frames
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/jabbithole_vendors.{
  type Page, type Row, InCredits, NoCost, OtherCost,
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

/// A creature of the client's Creature2 table: its id, the text of its name and its mark.
pub type Creature {
  Creature(id: Int, name: String, mark: Mark)
}

/// What the rule reads besides the spawns: the pages with a Sells tab, every Creature2 row with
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
  /// The client's row names one buy currency, which the load does not read.
  OneCurrency
  /// The client's row names two buy currencies.
  TwoCurrencies
  /// The client prices the item in credits and the record shows something else.
  RecordPricedOtherwise
  /// The client's row sells a lot of 0.
  NoBuyLot
  /// The load has no credit price for another cause.
  NoPrice
}

/// Why a creature takes no list.
pub type NoList {
  NoPageOfTheName
  NoPageInTheZones
  DifferentLists(urls: List(String))
  SpawnOutsideTheZones
}

/// What the rule did with one creature. `pages` of `Sells` are the matching pages that hold its
/// list, in address order; the first is the one the list is taken from.
pub type Outcome {
  Sells(
    creature_id: Int,
    mark: Mark,
    pages: List(Page),
    stock: List(Stock),
    left_out: List(RowReason),
  )
  EmptyShop(creature_id: Int, why: NoList)
  Unsold(creature_id: Int, mark: Mark, why: NoList)
}

/// Why the rule refuses the run.
pub type Refusal {
  /// A row of a list a creature takes names an item the client's table lacks.
  UnknownItem(item2_id: Int, url: String)
}

/// How the pages with a Sells tab stood.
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
    marked_without_a_list: Int,
    crafting_without_a_list: Int,
    rows: Int,
    stocked: Int,
    deprecated: Int,
    one_currency: Int,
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
  |> list.sort(fn(first, second) { int.compare(first.id, second.id) })
  |> list.filter_map(fn(creature) {
    dict.get(spawns_of, creature.id)
    |> result.map(fn(spawns) { #(creature, spawns) })
  })
  |> list.try_map(fn(entry) {
    let #(creature, spawns) = entry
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
    Ok(case creature.mark {
      Shop -> EmptyShop(creature_id: creature.id, why:)
      NotAVendor | Crafting ->
        Unsold(creature_id: creature.id, mark: creature.mark, why:)
    })
  }
  let lists = list.map(matching, items_of) |> list.unique
  case matching, lists {
    [], _ ->
      case named {
        [] -> no_list(NoPageOfTheName)
        [_, ..] -> no_list(NoPageInTheZones)
      }
    [first, ..], [_] -> {
      let every_spawn_held =
        list.all(spawns, fn(spawn) { list.any(matching, holds(_, spawn)) })
      case every_spawn_held {
        False -> no_list(SpawnOutsideTheZones)
        True -> sells(inputs:, creature:, pages: matching, taken: first)
      }
    }
    _, _ ->
      no_list(DifferentLists(urls: list.map(matching, fn(page) { page.url })))
  }
}

/// The items a page sells, in item order: what two lists are compared by.
fn items_of(page: Page) -> List(Int) {
  list.map(page.rows, fn(row) { row.item2_id }) |> list.sort(int.compare)
}

/// The creature's list, each row at its place on the page: stocked or left out.
fn sells(
  inputs inputs: Inputs,
  creature creature: Creature,
  pages pages: List(Page),
  taken taken: Page,
) -> Result(Outcome, Refusal) {
  use checked <- result.map(
    list.index_map(taken.rows, fn(row, index) { #(index + 1, row) })
    |> list.try_map(fn(entry) {
      check_row(
        tables: inputs.tables,
        position: entry.0,
        row: entry.1,
        url: taken.url,
      )
    }),
  )
  let #(stock, left_out) = result.partition(checked)
  Sells(
    creature_id: creature.id,
    mark: creature.mark,
    pages:,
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
  case vendor.check_item(tables:, item_id: item2_id) {
    Error(vendor.NoItemRow(..)) -> Error(UnknownItem(item2_id:, url:))
    Error(vendor.NoBuyLot(..)) -> Ok(Error(NoBuyLot))
    Error(vendor.NoPrice(error: item_price.OtherCurrency(..))) ->
      currencies_of(tables:, item2_id:, url:) |> result.map(Error)
    Error(vendor.NoPrice(..)) -> Ok(Error(NoPrice))
    // a deprecated item has no price to disagree with
    Ok(None) -> Ok(Ok(Stock(position:, item2_id:, deprecated: True)))
    Ok(Some(_)) ->
      Ok(case row.cost {
        OtherCost -> Error(RecordPricedOtherwise)
        InCredits | NoCost -> Ok(Stock(position:, item2_id:, deprecated: False))
      })
  }
}

/// Whether the row the load refused for its currency names one buy currency or two.
fn currencies_of(
  tables tables: store.Tables,
  item2_id item2_id: Int,
  url url: String,
) -> Result(RowReason, Refusal) {
  use item <- result.map(
    item2.get(tables:, id: Item2Id(item2_id))
    |> result.replace_error(UnknownItem(item2_id:, url:)),
  )
  let names = fn(number) {
    currency_kind.names_a_currency(currency_kind.kind_of(number:))
  }
  case names(item.currency_type_id0), names(item.currency_type_id1) {
    True, True -> TwoCurrencies
    _, _ -> OneCurrency
  }
}

/// How each page with a Sells tab stood: taken by a creature, or why by none.
pub fn page_counts(
  inputs inputs: Inputs,
  spawned spawned: List(Spawned),
  outcomes outcomes: List(Outcome),
) -> PageCounts {
  let used =
    list.flat_map(outcomes, fn(outcome) {
      case outcome {
        Sells(pages:, ..) -> list.map(pages, fn(page) { page.url })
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
  let with_spawns =
    set.from_list(list.map(spawned, fn(row) { row.creature_id }))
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
  let zero = Counts(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
  list.fold(outcomes, zero, fn(counts, outcome) {
    case outcome {
      Sells(mark:, stock:, left_out:, ..) ->
        counted_list(counts:, mark:, stock:, left_out:)
      EmptyShop(..) ->
        Counts(
          ..counts,
          empty_shops: counts.empty_shops + 1,
          marked_without_a_list: counts.marked_without_a_list + 1,
        )
      Unsold(mark: Crafting, ..) ->
        Counts(
          ..counts,
          marked_without_a_list: counts.marked_without_a_list + 1,
          crafting_without_a_list: counts.crafting_without_a_list + 1,
        )
      Unsold(mark: NotAVendor, ..) | Unsold(mark: Shop, ..) -> counts
    }
  })
}

/// The counts with one more creature that takes a list, and its rows.
fn counted_list(
  counts counts: Counts,
  mark mark: Mark,
  stock stock: List(Stock),
  left_out left_out: List(RowReason),
) -> Counts {
  let sold = list.count(stock, fn(row) { !row.deprecated })
  let reason = fn(wanted) {
    list.count(left_out, fn(found) { found == wanted })
  }
  Counts(
    ..counts,
    with_a_list: counts.with_a_list + 1,
    with_a_list_marked: counts.with_a_list_marked
      + frames.bit(mark != NotAVendor),
    sell_something: counts.sell_something + frames.bit(sold > 0),
    largest_stock: int.max(counts.largest_stock, sold),
    rows: counts.rows + list.length(stock) + list.length(left_out),
    stocked: counts.stocked + sold,
    deprecated: counts.deprecated + list.length(stock) - sold,
    one_currency: counts.one_currency + reason(OneCurrency),
    two_currencies: counts.two_currencies + reason(TwoCurrencies),
    record_priced_otherwise: counts.record_priced_otherwise
      + reason(RecordPricedOtherwise),
    no_buy_lot: counts.no_buy_lot + reason(NoBuyLot),
    no_price: counts.no_price + reason(NoPrice),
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
      Sells(pages: [page, ..], stock:, left_out:, ..) ->
        Ok(line(
          int.to_string(list.length(stock))
          <> " rows of "
          <> page.url
          <> " (captured "
          <> page.captured
          <> "), "
          <> int.to_string(list.length(left_out))
          <> " left out",
        ))
      Sells(pages: [], ..) -> Error(Nil)
      EmptyShop(why:, ..) -> Ok(line("an empty window: " <> describe(why:)))
      Unsold(mark: NotAVendor, ..) -> Error(Nil)
      Unsold(mark: Crafting, why:, ..) | Unsold(mark: Shop, why:, ..) ->
        Ok(line("no window: " <> describe(why:)))
    }
  })
}

fn describe(why why: NoList) -> String {
  case why {
    NoPageOfTheName -> "no page with a Sells tab has the creature's name"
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
      missing: "an item the client prices in credits that retail sold for another currency or an item: no vendor stocks it",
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
