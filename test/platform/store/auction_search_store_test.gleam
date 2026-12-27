//// The item auction's searches and own list on the real store, against a migrated database of
//// the test's own. Expected values come from these places.
//// - The store's contract in the doc comments of `AuctionSearch` and `AuctionAnswer`
////   (`genesis_prime/platform/store/store`).
//// - `opcode.0x7dc`, `0x14075f140`: a search selects by a family, a category, a type or a list
////   of items; its filters bound a property, the level, the quality, the rune slots and the
////   buyout, or ask who may wear the item; it sorts by minimum bid, buyout, time left or a
////   property.
//// - `0x140761170`: a page holds 30 results (kAuctionSearchPageSize), and the answer gives how
////   many match in all.
//// - The design: an auction that ran out, or whose seller was deleted, is not found; a
////   deleted seller's auction stays in its leader's own list.
//// - A guess of the server's: an auction with no buyout sorts last by buyout in both
////   directions, a property an item does not give counts as 0 and equal ones go by id.
//// The store reads no table, so each item's Item2 id and search facts are what the test sends.

import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None}
import platform/store/account_store_support
import support/auction_store_support as house
import support/mail_store_support.{type Cast} as db
import tools/owned_test

/// An auction of a stack of one of `item2_id` in the bag slot `slot`, with these search facts.
fn listed(
  cast: Cast,
  who: db.Who,
  slot slot: Int,
  item2_id item2_id: Int,
  min_bid min_bid: Int,
  buyout buyout: Int,
  lifetime lifetime: Int,
  facts facts: store.AuctionFacts,
) -> Int {
  let item =
    db.give_item(
      store: cast.store,
      character_id: who.number,
      item2_id:,
      bag_index: slot,
      stack_count: 1,
    )
  let assert store.PostAuction(listing:, ..) as request =
    house.posting(cast, who, item:, min_bid:, buyout:)
  // A small fee and a high limit, so that a page's worth of posts stands.
  let listing =
    store.NewAuction(
      ..listing,
      fee: 1,
      listing_limit: 100,
      lifetime_seconds: lifetime,
      facts:,
    )
  let assert store.AuctionPosted(auction:, ..) =
    house.ask(cast, store.PostAuction(..request, listing:))
    as "the post stands"
  auction.auction_id
}

/// A search of everything of the family, ordered by minimum bid, with nothing filtered.
fn everything() -> store.AuctionSearch {
  store.AuctionSearch(
    select: store.ByFamily(family: 1),
    property_least: [],
    property_most: [],
    level_min: 0,
    level_max: 2_147_483_647,
    quality_min: 0,
    quality_max: 7,
    rune_slots: [],
    buyout_max: 0,
    wearable: store.Wearable(
      race_id: 0,
      class_id: 0,
      faction_id: 0,
      level: 0,
      proficiencies: 0,
    ),
    order: store.ByMinBid,
    reverse: False,
    page: 0,
  )
}

/// How many match in all, and the ids of the page.
fn found(cast: Cast, search: store.AuctionSearch) -> #(Int, List(Int)) {
  let assert store.AuctionsFound(total:, auctions:) =
    house.ask(cast, store.SearchAuctions(search:))
    as "a search is answered with what it found"
  #(total, list.map(auctions, fn(auction) { auction.auction_id }))
}

const week = 604_800

pub fn auction_search_selects_by_family_category_type_or_items_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let make = fn(slot, item2_id, family, category, item_type) {
    listed(
      cast,
      db.mine(cast),
      slot:,
      item2_id:,
      min_bid: 10 + slot,
      buyout: 0,
      lifetime: week,
      facts: store.AuctionFacts(..house.facts(), family:, category:, item_type:),
    )
  }
  let armor = make(0, 1139, 1, 3, 19)
  let gloves = make(1, 8491, 1, 3, 16)
  let weapon = make(2, 13_411, 2, 8, 51)
  let ran_out = make(3, 1139, 1, 3, 19)
  house.run_out(cast, ran_out)
  // Its seller is deleted, and it runs on for its leader.
  let orphan =
    listed(
      cast,
      db.theirs(cast),
      slot: 0,
      item2_id: 1139,
      min_bid: 100,
      buyout: 0,
      lifetime: week,
      facts: house.facts(),
    )
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, db.mine(cast), orphan, 100))
  assert account_store_support.ask(
      store: cast.store,
      request: db.deletion(account: cast.account, character_id: cast.theirs),
    )
    == db.deleted()
  let by = fn(select) {
    found(cast, store.AuctionSearch(..everything(), select:))
  }
  assert by(store.ByFamily(family: 1)) == #(2, [armor, gloves])
  assert by(store.ByCategory(category: 8)) == #(1, [weapon])
  assert by(store.ByType(item_type: 16)) == #(1, [gloves])
  assert by(store.ByItems(item2_ids: [13_411, 1139])) == #(2, [armor, weapon])
  assert by(store.ByItems(item2_ids: [999])) == #(0, [])
  let assert store.AuctionsSettled(auctions:, ..) =
    house.ask(cast, house.settling(db.mine(cast)))
  assert list.any(auctions, fn(auction) { auction.auction_id == orphan })
    as "its leader's own list holds it"
  account_store_support.stop(cast.store)
}

pub fn auction_search_filters_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let plain =
    listed(
      cast,
      db.mine(cast),
      slot: 0,
      item2_id: 1139,
      min_bid: 10,
      buyout: 100,
      lifetime: week,
      facts: store.AuctionFacts(
        ..house.facts(),
        item_level: 10,
        quality: 2,
        required_level: 10,
      ),
    )
  let special =
    listed(
      cast,
      db.mine(cast),
      slot: 1,
      item2_id: 1139,
      min_bid: 20,
      buyout: 500,
      lifetime: week,
      facts: store.AuctionFacts(
        ..house.facts(),
        item_level: 40,
        quality: 5,
        required_level: 40,
        race_mask: 0b1000,
        class_mask: 0b10,
        faction_id: 166,
        proficiency_mask: 4,
        rune_types: [1, 1, 3],
        properties: [#(35, 12.5), #(42, 3.0)],
      ),
    )
  let unbuyable =
    listed(
      cast,
      db.mine(cast),
      slot: 2,
      item2_id: 1139,
      min_bid: 30,
      buyout: 0,
      lifetime: week,
      facts: store.AuctionFacts(..house.facts(), item_level: 25, quality: 3),
    )
  let all = everything()
  let wearable = fn(race_id, class_id, faction_id, level, proficiencies) {
    store.AuctionSearch(
      ..all,
      wearable: store.Wearable(
        race_id:,
        class_id:,
        faction_id:,
        level:,
        proficiencies:,
      ),
    )
  }
  list.each(
    [
      #(
        "a property at least",
        store.AuctionSearch(..all, property_least: [#(35, 12.5)]),
        [special],
      ),
      #(
        "a property at most, an item without it counting as 0",
        store.AuctionSearch(..all, property_most: [#(35, 1.0)]),
        [plain, unbuyable],
      ),
      #(
        "two properties",
        store.AuctionSearch(..all, property_least: [#(35, 1.0), #(42, 4.0)]),
        [],
      ),
      #("a level", store.AuctionSearch(..all, level_min: 20, level_max: 30), [
        unbuyable,
      ]),
      #(
        "a quality",
        store.AuctionSearch(..all, quality_min: 3, quality_max: 5),
        [special, unbuyable],
      ),
      #(
        "two slots of a type",
        store.AuctionSearch(..all, rune_slots: [#(1, 2)]),
        [
          special,
        ],
      ),
      #(
        "more slots than it has",
        store.AuctionSearch(..all, rune_slots: [#(3, 2)]),
        [],
      ),
      #("a buyout", store.AuctionSearch(..all, buyout_max: 100), [plain]),
      #("a race", wearable(1, 0, 0, 0, 0), [plain, unbuyable]),
      #("the item's race", wearable(4, 0, 0, 0, 0), [plain, special, unbuyable]),
      #("a class", wearable(0, 1, 0, 0, 0), [plain, unbuyable]),
      #("a faction", wearable(0, 0, 167, 0, 0), [plain, unbuyable]),
      #("a level of the wearer", wearable(0, 0, 0, 25, 0), [plain, unbuyable]),
      #("a proficiency", wearable(0, 0, 0, 0, 1), [plain, unbuyable]),
      #("the item's proficiency", wearable(0, 0, 0, 0, 4), [
        plain,
        special,
        unbuyable,
      ]),
    ],
    fn(row) {
      let #(what, search, expected) = row
      assert found(cast, search) == #(list.length(expected), expected) as what
    },
  )
  account_store_support.stop(cast.store)
}

pub fn auction_search_sorts_and_caps_a_page_at_30_results_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let make = fn(slot, min_bid, buyout, lifetime, value) {
    listed(
      cast,
      db.mine(cast),
      slot:,
      item2_id: 1139,
      min_bid:,
      buyout:,
      lifetime:,
      facts: store.AuctionFacts(..house.facts(), properties: value),
    )
  }
  let a = make(0, 30, 0, 3000, [#(35, 1.0)])
  let b = make(1, 10, 900, 2000, [#(35, 3.0)])
  let c = make(2, 20, 400, 1000, [])
  // A bid over the minimum is what a minimum bid sorts by.
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, db.theirs(cast), b, 40))
  let by = fn(order, reverse) {
    found(cast, store.AuctionSearch(..everything(), order:, reverse:)).1
  }
  assert by(store.ByMinBid, False) == [c, a, b]
  assert by(store.ByMinBid, True) == [b, a, c]
  assert by(store.ByBuyout, False) == [c, b, a]
  assert by(store.ByBuyout, True) == [b, c, a] as "no buyout is last both ways"
  assert by(store.ByTimeLeft, False) == [c, b, a]
  assert by(store.ByTimeLeft, True) == [a, b, c]
  assert by(store.ByProperty(property_id: 35), False) == [c, a, b]
  assert by(store.ByProperty(property_id: 35), True) == [b, a, c]
  // 31 auctions make a page of 30 and one more, and equal ones go by id.
  let more =
    int.range(from: 3, to: 31, with: [], run: fn(ids, slot) {
      [make(slot, 100, 0, week, []), ..ids]
    })
    |> list.reverse
  let all = list.append([c, a, b], more)
  let page = fn(page) {
    found(cast, store.AuctionSearch(..everything(), page:))
  }
  assert page(0) == #(31, list.take(all, 30))
  assert page(1) == #(31, list.drop(all, 30))
  assert page(2) == #(31, [])
  account_store_support.stop(cast.store)
}

pub fn own_auction_list_holds_listings_and_led_bids_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let make = fn(who, slot) {
    listed(
      cast,
      who,
      slot:,
      item2_id: 1139,
      min_bid: 100,
      buyout: 0,
      lifetime: week,
      facts: house.facts(),
    )
  }
  let first = make(db.mine(cast), 0)
  let _second = make(db.theirs(cast), 0)
  let third = make(db.theirs(cast), 1)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, db.mine(cast), third, 100))
  let assert store.AuctionsSettled(
    ended: [],
    auctions:,
    next_end_in_ms: option_next,
  ) = house.ask(cast, house.settling(db.mine(cast)))
  assert list.map(auctions, fn(auction) { auction.auction_id })
    == [first, third]
  assert option_next != None
  account_store_support.stop(cast.store)
}
