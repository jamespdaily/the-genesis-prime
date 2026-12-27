//// The rule of the vendor import (`tools/retail_creature_vendor`). Expected values come from
//// these places.
//// - A page matches a creature as the drop import matches it (`tools/retail_zone_match`):
////   the plain name, and a zone that holds the creature's spawns; several different lists
////   are not guessed between (Jim, 2026-12-02). The planted places are
////   `support/retail_drops_support.geography`: MapZone 15 holds area 100, 16 holds area 200.
//// - A stocked item is named by its position (0x140097ae0).
//// - The client prices a row in its own currency columns when either is set, else in computed
////   credits (BuildItemPrices 0x14040d160). The items are rows of the client's committed
////   Item2 table: 12044, 14838 and 20791 are priced in credits, 17201 names one currency,
////   74914 names one under flags 0x200 (currency type 15), 81325 sells a lot of 0, 17194 has
////   a tradeskill additive and 12078 is deprecated.
//// - A MiniMapMarker row whose Lua name starts `Vendor` marks a vendor. That the crafting
////   vendors (`VendorTradeskill`) get no empty window is the server's guess.
//// - A creature with a bank bit (`Creature2.activationFlags.bank`) or of creation type 12 (a
////   mailbox) has a window the client would pass over for the vendor's (0x14047a060).

import genesis_prime/data/kind/creation_type
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import gleam/list
import support/character_tables
import support/fixture_tables
import support/planted_table
import support/retail_drops_support as support
import tools/jabbithole_vendors.{
  type Page, InCredits, NoCost, OtherCost, Page, Row,
}
import tools/owned_test
import tools/retail_creature_vendor.{
  type Mark, Crafting, CraftingMark, Creature, CurrencyType15, DifferentLists,
  EmptyShop, NoBuyLot, NoPageInTheZones, NoPageOfTheName, NotAVendor, NotMarked,
  OwnWindow, RecordPricedOtherwise, Sells, Shop, SpawnOutsideTheZones, Stock,
  TwoCurrencies, Unsold,
}

fn page(name name: String, url url: String, items items: List(Int)) -> Page {
  Page(
    zone: 15,
    name:,
    url:,
    captured: "20170902095552",
    rows: list.map(items, Row(item2_id: _, cost: InCredits)),
  )
}

fn inputs(
  creatures creatures: List(#(Int, String, Mark)),
  pages pages: List(Page),
) -> retail_creature_vendor.Inputs {
  retail_creature_vendor.Inputs(
    pages:,
    creatures: list.map(creatures, fn(creature) {
      support.vendor_creature(
        id: creature.0,
        name: creature.1,
        mark: creature.2,
      )
    }),
    geography: support.geography(),
    tables: character_tables.shared(),
  )
}

/// What the rule did with creature 1, a shop by its mark, of one name and area.
fn outcome(
  name name: String,
  areas areas: List(Int),
  pages pages: List(Page),
) -> retail_creature_vendor.Outcome {
  let assert Ok([outcome]) =
    retail_creature_vendor.plan(
      inputs: inputs(creatures: [#(1, name, Shop)], pages:),
      spawned: list.map(areas, support.spawn(creature_id: 1, area: _)),
    )
    as "one spawned creature gives one outcome"
  outcome
}

fn stock_of(
  outcome: retail_creature_vendor.Outcome,
) -> List(retail_creature_vendor.Stock) {
  let assert Sells(stock:, ..) = outcome as "the creature takes a list"
  stock
}

pub fn a_creature_takes_the_sells_list_of_the_page_of_its_name_whose_zone_holds_its_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  let here = page(name: "Ann", url: "page/here", items: [12_044, 14_838])
  let elsewhere =
    Page(..page(name: "Ann", url: "page/there", items: [20_791]), zone: 16)
  let other = page(name: "Bo", url: "page/bo", items: [20_791])
  let assert Sells(creature_id: 1, taken:, same_list: [], stock:, ..) =
    outcome(name: "Ann <Supplier>", areas: [100], pages: [
      elsewhere,
      here,
      other,
    ])
    as "the title suffix is not part of the name"
  assert taken.url == "page/here" as "the page whose zone holds the spawn"
  assert stock
    == [
      Stock(position: 1, item2_id: 12_044, deprecated: False),
      Stock(position: 2, item2_id: 14_838, deprecated: False),
    ]
}

pub fn a_creature_with_no_page_in_its_spawn_zone_gets_no_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let elsewhere =
    Page(..page(name: "Ann", url: "page/there", items: [20_791]), zone: 16)
  assert outcome(name: "Ann", areas: [100], pages: [elsewhere])
    == EmptyShop(creature_id: 1, why: NoPageInTheZones)
    as "the page's zone holds no spawn"
  assert outcome(name: "Zed", areas: [100], pages: [elsewhere])
    == EmptyShop(creature_id: 1, why: NoPageOfTheName)
    as "no page has the name"
  let here = page(name: "Ann", url: "page/here", items: [12_044])
  assert outcome(name: "Ann", areas: [100, 200], pages: [here])
    == EmptyShop(creature_id: 1, why: SpawnOutsideTheZones)
    as "one spawn stands outside the page's zone"
}

pub fn different_sells_lists_are_not_guessed_between_and_identical_ones_give_the_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = page(name: "Ann", url: "page/one", items: [12_044])
  let second = page(name: "Ann", url: "page/two", items: [14_838])
  assert outcome(name: "Ann", areas: [100], pages: [first, second])
    == EmptyShop(
      creature_id: 1,
      why: DifferentLists(urls: ["page/one", "page/two"]),
    )
    as "two different lists"
  let same = page(name: "Ann", url: "page/two", items: [12_044])
  assert stock_of(outcome(name: "Ann", areas: [100], pages: [first, same]))
    == [Stock(position: 1, item2_id: 12_044, deprecated: False)]
    as "identical lists count as one"
  let ordered = page(name: "Ann", url: "page/one", items: [12_044, 14_838])
  let reordered = page(name: "Ann", url: "page/two", items: [14_838, 12_044])
  assert stock_of(
      outcome(name: "Ann", areas: [100], pages: [reordered, ordered]),
    )
    == [
      Stock(position: 1, item2_id: 12_044, deprecated: False),
      Stock(position: 2, item2_id: 14_838, deprecated: False),
    ]
    as "the same items in another order are one list, in the first address's order"
  let priced_otherwise =
    Page(..reordered, rows: [
      Row(item2_id: 14_838, cost: OtherCost),
      Row(item2_id: 12_044, cost: OtherCost),
    ])
  assert stock_of(
      outcome(name: "Ann", areas: [100], pages: [priced_otherwise, ordered]),
    )
    == [
      Stock(position: 1, item2_id: 12_044, deprecated: False),
      Stock(position: 2, item2_id: 14_838, deprecated: False),
    ]
    as "and the first address's cost cells decide its rows"
  let far = Page(..same, zone: 16)
  assert stock_of(outcome(name: "Ann", areas: [100, 200], pages: [first, far]))
    == [Stock(position: 1, item2_id: 12_044, deprecated: False)]
    as "identical lists on two pages cover the spawns of both zones"
}

pub fn a_stocked_row_takes_its_place_on_the_page_as_its_position_test() -> Nil {
  use <- owned_test.run(60_000)
  let listed =
    page(name: "Ann", url: "page/ann", items: [12_044, 81_325, 14_838, 12_078])
  assert stock_of(outcome(name: "Ann", areas: [100], pages: [listed]))
    == [
      Stock(position: 1, item2_id: 12_044, deprecated: False),
      Stock(position: 3, item2_id: 14_838, deprecated: False),
      Stock(position: 4, item2_id: 12_078, deprecated: True),
    ]
    as "the row left out keeps its place, and the deprecated row is written"
}

pub fn a_row_the_vendor_load_would_refuse_is_left_out_and_counted_by_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(table: "Item2", id: 15_393, with: [
    #("currencyTypeId1", planted_table.Integer(2)),
  ])
  let listed =
    page(name: "Ann", url: "page/ann", items: [
      12_044, 74_914, 15_393, 81_325, 17_201, 17_194,
    ])
  let assert Ok([Sells(stock:, left_out:, ..)]) =
    retail_creature_vendor.plan(
      inputs: retail_creature_vendor.Inputs(
        ..inputs(creatures: [#(1, "Ann", NotAVendor)], pages: [listed]),
        tables:,
      ),
      spawned: [support.spawn(creature_id: 1, area: 100)],
    )
    as "a creature with a list sells, whatever its mark"
  assert stock
    == [
      Stock(position: 1, item2_id: 12_044, deprecated: False),
      Stock(position: 5, item2_id: 17_201, deprecated: False),
      Stock(position: 6, item2_id: 17_194, deprecated: False),
    ]
    as "a row priced in one currency and an additive are stocked"
  assert left_out == [CurrencyType15, TwoCurrencies, NoBuyLot]
    as "one reason for each row the load would refuse, in page order"
}

pub fn a_credit_item_the_record_prices_outside_credits_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let listed =
    Page(..page(name: "Ann", url: "page/ann", items: []), rows: [
      Row(item2_id: 12_044, cost: OtherCost),
      Row(item2_id: 14_838, cost: InCredits),
      Row(item2_id: 20_791, cost: NoCost),
      Row(item2_id: 12_078, cost: OtherCost),
    ])
  let assert Sells(stock:, left_out:, ..) =
    outcome(name: "Ann", areas: [100], pages: [listed])
  assert stock
    == [
      Stock(position: 2, item2_id: 14_838, deprecated: False),
      Stock(position: 3, item2_id: 20_791, deprecated: False),
      Stock(position: 4, item2_id: 12_078, deprecated: True),
    ]
    as "a cell with no cost says nothing against the client's price, and a deprecated item has none to disagree with"
  assert left_out == [RecordPricedOtherwise]
  list.each(
    [
      #(17_201, OtherCost, False, "the client prices it in another currency"),
      #(12_044, OtherCost, True, "the client prices it in credits"),
      #(12_044, InCredits, False, "both say coin"),
      #(12_044, NoCost, False, "the record says nothing"),
    ],
    fn(row) {
      let #(item2_id, cost, expected, reason) = row
      let assert Ok(item) =
        item2.get(tables: character_tables.shared(), id: Item2Id(item2_id))
        as "the committed table holds the item"
      assert retail_creature_vendor.priced_otherwise(item:, cost:) == expected
        as reason
    },
  )
}

pub fn a_marked_vendor_without_a_list_gets_an_empty_vendor_unless_its_marker_is_tradeskill_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("VendorGeneral", Shop),
      #("VendorArmor", Shop),
      #("VendorTradeskill", Crafting),
      #("Vendor", Shop),
      #("VendorFlight", NotAVendor),
      #("VendorHousing", NotAVendor),
      #("VendorFortune", NotAVendor),
      #("Trainer", NotAVendor),
      #("", NotAVendor),
    ],
    fn(row) {
      assert retail_creature_vendor.mark_of(lua_name: row.0) == row.1 as row.0
    },
  )
  let assert Ok(outcomes) =
    retail_creature_vendor.plan(
      inputs: inputs(
        creatures: [
          #(1, "Ann", Shop),
          #(2, "Bo", Crafting),
          #(3, "Cy", NotAVendor),
          #(4, "Unspawned", Shop),
        ],
        pages: [],
      ),
      spawned: list.map([1, 2, 3], support.spawn(creature_id: _, area: 100)),
    )
  assert outcomes
    == [
      EmptyShop(creature_id: 1, why: NoPageOfTheName),
      Unsold(creature_id: 2, because: CraftingMark, why: NoPageOfTheName),
      Unsold(creature_id: 3, because: NotMarked, why: NoPageOfTheName),
    ]
    as "only the spawned shop gets an empty window"
  let shop = support.vendor_creature(id: 1, name: "Ann", mark: Shop)
  list.each(
    [
      #(Creature(..shop, activation_flags: 0x1), "a bank"),
      #(Creature(..shop, activation_flags: 0x10000000), "a realm bank"),
      #(Creature(..shop, creation_type: creation_type.Mailbox), "a mailbox"),
    ],
    fn(row) {
      let #(creature, window) = row
      let outcomes_over = fn(pages) {
        retail_creature_vendor.plan(
          inputs: retail_creature_vendor.Inputs(
            ..inputs(creatures: [], pages:),
            creatures: [creature],
          ),
          spawned: [support.spawn(creature_id: 1, area: 100)],
        )
      }
      assert outcomes_over([])
        == Ok([
          Unsold(creature_id: 1, because: OwnWindow, why: NoPageOfTheName),
        ])
        as { window <> " of a shop's mark keeps its own window" }
      let listed = page(name: "Ann", url: "page/ann", items: [12_044])
      let assert Ok([Sells(stock: [_], ..)]) = outcomes_over([listed])
        as { window <> " with a retail list sells it" }
    },
  )
}
