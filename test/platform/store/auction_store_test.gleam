//// The item auction's writes on the real store, against a migrated database of the test's own.
//// Expected values come from these places.
//// - The store's contract in the doc comments of `AuctionRequest` and `AuctionAnswer`
////   (`genesis_prime/platform/store/store`): a post, a bid, a cancel or a settlement changes all
////   it names or nothing, and the database is the only copy of the auctions.
//// - The design: the item leaves the bags at the post and keeps its guid and its words; the
////   goods and the money of a sale come by mail; an outbid leader's money comes back by mail; a
////   leader that buys pays the difference; a seller deleted while another leads leaves the
////   auction running for its leader.
//// - GameFormula 1075 `dataint0`: the seller's fee is 12 percent, rounded down.
//// - `0x1406b1300`: a letter's body is numbers divided by `:`: won `auction:item:bid`, sold
////   `auction:item:bid:fee`, outbid `auction:item:old:new`, expired and cancelled
////   `auction:item:minimum:buyout`.
//// - `MailSystemLib.EmailType` and `0x1406b1300`: an auction letter has sender type 5, a number
////   as its text value, an auctioneer as its creature and two texts of the client.
//// The store reads no table, so the item's Item2 id and its search facts are what the test
//// sends.

import genesis_prime/character/mail/mail
import genesis_prime/data/message/mail_entry
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/market/auction.{
  Cancelled, Expired, Outbid, Sold, Won,
}
import genesis_prime/platform/store/store.{type MailKind, Auctioned}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import platform/store/account_store_support
import platform/store/guild_store_support
import pog
import support/account_race_support
import support/auction_store_support as house
import support/character_support
import support/character_tables
import support/crafted_support
import support/event_wait
import support/mail_store_support.{type Cast} as db
import support/table_lock_support
import tools/owned_test

/// A third character of the account, holding the cast's credits.
fn third(cast: Cast) -> house.Who {
  let number =
    character_support.insert(
      pool: cast.store.pool,
      account: cast.account,
      name: "Cy Dell",
      class_id: 1,
      path: 2,
    )
  db.set_credits(
    store: cast.store,
    character_id: number,
    amount: db.cast_credits,
  )
  house.Who(cast.account, number, house.login(cast, number))
}

/// Each auction's id, seller, leader and current bid, 0 for no one.
fn auctions(cast: Cast) -> List(#(Int, Int, Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select auction_id, coalesce(seller_id, 0), coalesce(top_bidder_id, 0), current_bid from \"character\".market_auction order by auction_id",
    )
    |> pog.returning({
      use auction_id <- decode.field(0, decode.int)
      use seller <- decode.field(1, decode.int)
      use bidder <- decode.field(2, decode.int)
      use bid <- decode.field(3, decode.int)
      decode.success(#(auction_id, seller, bidder, bid))
    })
    |> pog.execute(cast.store.pool)
    as "the auctions were read"
  returned.rows
}

/// The guid of each stack in the character's bags.
fn bags(cast: Cast, who: house.Who) -> List(Int) {
  list.map(db.bags_of(store: cast.store, character_id: who.number), fn(stack) {
    stack.0
  })
}

fn mails(cast: Cast, who: house.Who) -> List(store.StoredMail) {
  db.settle(
    store: cast.store,
    account: who.account,
    character_id: who.number,
    epoch: who.epoch,
  )
}

/// Each letter's kind, body, credits and the guid of each of its items.
fn letters(
  cast: Cast,
  who: house.Who,
) -> List(#(MailKind, String, Int, List(Int))) {
  list.map(mails(cast, who), fn(sent) {
    #(
      sent.kind,
      sent.body,
      sent.gift_credits,
      list.map(sent.items, fn(held) { held.item_guid }),
    )
  })
}

fn body(numbers: List(Int)) -> String {
  numbers |> list.map(int.to_string) |> string.join(":")
}

/// Holds the auction's advisory lock, so that each write that names it waits.
fn holding_auction(cast: Cast, auction_id: Int) -> table_lock_support.Lock {
  db.holding_rows(
    store: cast.store,
    query: "select 1 from (select pg_advisory_xact_lock(119, $1::int)) as held",
    id: auction_id,
  )
}

fn holding_character(cast: Cast, who: house.Who) -> table_lock_support.Lock {
  db.holding_rows(
    store: cast.store,
    query: "select 1 from character where character_id = $1 for update",
    id: who.number,
  )
}

/// Asks the request and waits until `waiting` statements of the store wait.
fn waiting(
  cast: Cast,
  request: store.Request,
  waiting waiting: Int,
) -> process.Subject(store.Answer) {
  let replies = process.new_subject()
  db.asked(store: cast.store, request:, replies:)
  db.waiting_for(store: cast.store, count: waiting, what: "the ask to wait")
  replies
}

fn answered(replies: process.Subject(store.Answer)) -> store.AuctionAnswer {
  let assert store.ForAuctionHouse(answer) =
    account_race_support.answered(replies)
    as "an auction request is answered"
  answer
}

/// Both asked while the auction is held, so each has read nothing when the other waits too.
fn at_once(
  cast: Cast,
  auction_id: Int,
  first: store.AuctionRequest,
  second: store.AuctionRequest,
) -> #(store.AuctionAnswer, store.AuctionAnswer) {
  let gate = holding_auction(cast, auction_id)
  let one = waiting(cast, store.AuctionHouse(first), waiting: 1)
  let two = waiting(cast, store.AuctionHouse(second), waiting: 2)
  table_lock_support.release_lock(gate)
  #(answered(one), answered(two))
}

pub fn auction_post_escrows_the_item_and_answers_ok_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let item = house.held(cast, house.mine(cast), 0)
  let assert store.AuctionPosted(
    auction:,
    credits: 4900,
    next_end_in_ms: Some(next),
  ) =
    house.ask(
      cast,
      house.posting(cast, house.mine(cast), item:, min_bid: 100, buyout: 500),
    )
  assert auction.min_bid == 100
    && auction.buyout == 500
    && auction.current_bid == 0
    && auction.bidder == None
  let assert Some(seller) = auction.seller
  assert store.character_id_number(seller.character_id) == cast.mine
  assert auction.item.item_guid == item.item_guid
    && auction.item.item2_id == Item2Id(1139)
    && auction.item.stack_count == 1
  assert next > 604_700_000 && next <= 604_800_000
  assert bags(cast, house.mine(cast)) == []
  assert house.credits(cast, house.mine(cast)) == 4900
  assert auctions(cast) == [#(auction.auction_id, cast.mine, 0, 0)]
  // The statement takes only the stack as the request holds it, in the bags and with no time.
  let other = house.held(cast, house.mine(cast), 1)
  let change = fn(set) {
    house.run(
      cast,
      "update character_item set "
        <> set
        <> " where item_guid = "
        <> int.to_string(other.item_guid),
    )
  }
  let request =
    house.posting(cast, house.mine(cast), item: other, min_bid: 100, buyout: 0)
  list.each(
    [
      #("worn", "location = 0, bag_index = 29", "location = 1, bag_index = 1"),
      #("banked", "location = 2", "location = 1"),
      #("timed", "expires_at_unix_ms = 1", "expires_at_unix_ms = null"),
      #("moved", "bag_index = 9", "bag_index = 1"),
      #("counted", "stack_count = 2", "stack_count = 1"),
      #("rerolled", "random_stats = (1::bigint << 56) | 5", "random_stats = 0"),
      #("bound", "item_flags = 1", "item_flags = 0"),
    ],
    fn(row) {
      let #(what, set, back) = row
      change(set)
      assert house.ask(cast, request) == store.AuctionNotHeld as what
      assert house.credits(cast, house.mine(cast)) == 4900 as what
      assert list.length(auctions(cast)) == 1 as what
      change(back)
    },
  )
  let assert store.AuctionPosted(..) = house.ask(cast, request)
  account_store_support.stop(cast.store)
}

pub fn a_posted_item_keeps_its_words_until_it_is_taken_from_mail_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let item = house.held(cast, house.mine(cast), 0)
  let guid = int.to_string(item.item_guid)
  let word = 72_057_594_037_927_941
  house.run(
    cast,
    "update character_item set random_stats = "
      <> int.to_string(word)
      <> ", charges = 3, item_flags = 1 where item_guid = "
      <> guid,
  )
  let crafted = crafted_support.overcharged(split: 7, maker: cast.theirs)
  house.run(
    cast,
    "insert into crafted_item (item_guid, core_item2_id, property_ids, charges, charge_step, split, crafter_character_id) values ("
      <> guid
      <> ", "
      <> int.to_string(crafted.core_item2_id.value)
      <> ", '{32,5,0,0,0}', '{1,-4,0,0,0}', 32, 7, "
      <> int.to_string(cast.theirs)
      <> ")",
  )
  let words =
    store.ItemWords(
      ..store.plain_words,
      random_stats: word,
      charges: 3,
      item_flags: 1,
      crafted: Some(crafted),
    )
  let item = store.HeldItem(..item, words:)
  let assert store.AuctionPosted(auction:, ..) =
    house.ask(
      cast,
      house.posting(cast, house.mine(cast), item:, min_bid: 100, buyout: 0),
    )
  assert auction.item.words == words
  let assert store.AuctionCancelled(auction: cancelled, ..) =
    house.ask(cast, house.cancelling(house.mine(cast), auction.auction_id))
  assert cancelled.item.words == words
  let assert [letter] = mails(cast, house.mine(cast))
  let assert [mailed] = letter.items
  assert mailed.item_guid == item.item_guid && mailed.words == words
  let assert store.MailItemTaken =
    db.ask(
      store: cast.store,
      request: db.take_item_request(
        account: cast.account,
        character_id: cast.mine,
        epoch: cast.epoch,
        mail_id: letter.mail_id,
        item_guid: item.item_guid,
        bag_index: 2,
      ),
    )
  let assert Ok(returned) =
    pog.query(
      "select held.random_stats, held.charges, held.item_flags, made.core_item2_id from character_item as held join crafted_item as made using (item_guid) where held.item_guid = $1",
    )
    |> pog.parameter(pog.int(item.item_guid))
    |> pog.returning({
      use random <- decode.field(0, decode.int)
      use charges <- decode.field(1, decode.int)
      use flags <- decode.field(2, decode.int)
      use core <- decode.field(3, decode.int)
      decode.success(#(random, charges, flags, core))
    })
    |> pog.execute(cast.store.pool)
    as "the taken item was read"
  assert returned.rows == [#(word, 3, 1, crafted.core_item2_id.value)]
  account_store_support.stop(cast.store)
}

pub fn outbid_player_gets_the_outbid_push_and_the_credits_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let other = third(cast)
  let id = house.listed(cast, house.mine(cast), 0, 100, 500)
  let assert store.AuctionBidTaken(
    credits: 4900,
    bought: False,
    outbid: None,
    ..,
  ) = house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  let assert store.AuctionBidTaken(
    auction:,
    credits: 4850,
    bought: False,
    outbid: Some(outbid),
    ..,
  ) = house.ask(cast, house.bidding(cast, other, id, 150))
  assert auction.current_bid == 150
  assert store.character_id_number(outbid.character_id) == cast.theirs
  assert auctions(cast) == [#(id, cast.mine, other.number, 150)]
  // The money comes back by letter, so the purse keeps what the bid took until it is taken.
  assert house.credits(cast, house.theirs(cast)) == 4900
  assert letters(cast, house.theirs(cast))
    == [#(Auctioned(Outbid), body([id, 1139, 100, 150]), 100, [])]
  assert letters(cast, other) == [] && letters(cast, house.mine(cast)) == []
  account_store_support.stop(cast.store)
}

pub fn auction_buyout_ends_the_auction_for_the_buyer_test() -> Nil {
  use <- owned_test.run(60_000)
  // A buyout with no bid before it.
  let cast = db.cast()
  let id = house.listed(cast, house.mine(cast), 0, 100, 500)
  let assert store.AuctionBidTaken(credits: 4500, bought: True, auction:, ..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 500))
  let guid = auction.item.item_guid
  assert auctions(cast) == []
  assert letters(cast, house.theirs(cast))
    == [#(Auctioned(Won), body([id, 1139, 500]), 0, [guid])]
  assert letters(cast, house.mine(cast))
    == [#(Auctioned(Sold), body([id, 1139, 500, 60]), 440, [])]
  // The leader buys: it pays the difference, and no one is outbid.
  let cast_two = db.cast()
  let id = house.listed(cast_two, house.mine(cast_two), 0, 100, 500)
  let assert store.AuctionBidTaken(..) =
    house.ask(
      cast_two,
      house.bidding(cast_two, house.theirs(cast_two), id, 100),
    )
  let assert store.AuctionBidTaken(
    credits: 4500,
    bought: True,
    outbid: None,
    ..,
  ) =
    house.ask(
      cast_two,
      house.bidding(cast_two, house.theirs(cast_two), id, 500),
    )
  let assert [#(Auctioned(Won), _, 0, [_])] =
    letters(cast_two, house.theirs(cast_two))
  // Another buys while one leads: the leader's money comes back.
  let cast_three = db.cast()
  let other = third(cast_three)
  let id = house.listed(cast_three, house.mine(cast_three), 0, 100, 500)
  let assert store.AuctionBidTaken(..) =
    house.ask(
      cast_three,
      house.bidding(cast_three, house.theirs(cast_three), id, 100),
    )
  let assert store.AuctionBidTaken(bought: True, outbid: Some(_), ..) =
    house.ask(cast_three, house.bidding(cast_three, other, id, 500))
  assert letters(cast_three, house.theirs(cast_three))
    == [#(Auctioned(Outbid), body([id, 1139, 100, 500]), 100, [])]
  account_store_support.stop(cast.store)
  account_store_support.stop(cast_two.store)
  account_store_support.stop(cast_three.store)
}

pub fn auction_cancel_returns_an_unbid_item_and_refuses_others_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let id = house.listed(cast, house.mine(cast), 0, 100, 500)
  let refused = fn(who, id) {
    let assert store.AuctionRefused(refusal:, auction:) =
      house.ask(cast, house.cancelling(who, id))
    #(refusal, option.is_some(auction))
  }
  assert refused(house.theirs(cast), id) == #(auction.NotFound, False)
    as "another's auction is not the asker's to see"
  assert refused(house.mine(cast), id + 1) == #(auction.NotFound, False)
  let assert store.AuctionCancelled(auction: cancelled, next_end_in_ms: None) =
    house.ask(cast, house.cancelling(house.mine(cast), id))
  assert auctions(cast) == []
  assert letters(cast, house.mine(cast))
    == [
      #(Auctioned(Cancelled), body([id, 1139, 100, 500]), 0, [
        cancelled.item.item_guid,
      ]),
    ]
  assert house.credits(cast, house.mine(cast)) == 4900
    as "the listing cost is kept"
  assert refused(house.mine(cast), id) == #(auction.NotFound, False)
  let id = house.listed(cast, house.mine(cast), 1, 100, 500)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  assert refused(house.mine(cast), id) == #(auction.AlreadyHasBid, True)
  let id = house.listed(cast, house.mine(cast), 2, 100, 500)
  house.run_out(cast, id)
  assert refused(house.mine(cast), id) == #(auction.NotFound, False)
    as "it ran out"
  account_store_support.stop(cast.store)
}

pub fn auction_ends_and_the_winner_gets_the_item_by_mail_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let id = house.listed(cast, house.mine(cast), 0, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 205))
  house.run_out(cast, id)
  let assert store.AuctionsSettled(
    ended: [ended],
    auctions: [],
    next_end_in_ms: None,
  ) = house.ask(cast, house.settling(house.mine(cast)))
  assert ended.auction_id == id && ended.current_bid == 205
  assert auctions(cast) == []
  assert letters(cast, house.theirs(cast))
    == [#(Auctioned(Won), body([id, 1139, 205]), 0, [ended.item.item_guid])]
  // 12 percent of 205 is 24.6, rounded down.
  assert letters(cast, house.mine(cast))
    == [#(Auctioned(Sold), body([id, 1139, 205, 24]), 181, [])]
  assert house.ask(cast, house.settling(house.theirs(cast)))
    == store.AuctionsSettled(ended: [], auctions: [], next_end_in_ms: None)
  // The winner may settle first.
  let id = house.listed(cast, house.mine(cast), 1, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  house.run_out(cast, id)
  let assert store.AuctionsSettled(ended: [_], ..) =
    house.ask(cast, house.settling(house.theirs(cast)))
  assert list.length(letters(cast, house.theirs(cast))) == 2
  assert list.length(letters(cast, house.mine(cast))) == 2
  account_store_support.stop(cast.store)
}

pub fn auction_with_no_bid_returns_the_item_and_sends_the_expired_push_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let id = house.listed(cast, house.mine(cast), 0, 100, 500)
  house.run_out(cast, id)
  let assert store.AuctionsSettled(ended: [ended], auctions: [], ..) =
    house.ask(cast, house.settling(house.mine(cast)))
  assert ended.current_bid == 0 && ended.bidder == None
  assert auctions(cast) == []
  assert letters(cast, house.mine(cast))
    == [
      #(Auctioned(Expired), body([id, 1139, 100, 500]), 0, [
        ended.item.item_guid,
      ]),
    ]
  assert house.credits(cast, house.mine(cast)) == 4900
  account_store_support.stop(cast.store)
}

pub fn an_auction_ended_by_both_sides_at_once_pays_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  let id = house.listed(cast, house.mine(cast), 0, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  house.run_out(cast, id)
  let #(one, two) =
    at_once(
      cast,
      id,
      house.settling(house.mine(cast)),
      house.settling(house.theirs(cast)),
    )
  let ended = fn(answer) {
    let assert store.AuctionsSettled(ended:, ..) = answer
    list.length(ended)
  }
  assert ended(one) + ended(two) == 1
    as "the later of the two finds the auction gone"
  let assert [#(Auctioned(Won), _, 0, [_])] = letters(cast, house.theirs(cast))
  let assert [#(Auctioned(Sold), _, 88, [])] = letters(cast, house.mine(cast))
  account_store_support.stop(cast.store)
}

pub fn a_bid_and_a_buyout_at_once_sell_the_item_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  let other = third(cast)
  let id = house.listed(cast, house.mine(cast), 0, 100, 500)
  let #(bid, bought) =
    at_once(
      cast,
      id,
      house.bidding(cast, house.theirs(cast), id, 100),
      house.bidding(cast, other, id, 500),
    )
  let assert store.AuctionBidTaken(bought: True, ..) = bought
  case bid {
    store.AuctionBidTaken(bought: False, ..) -> {
      assert letters(cast, house.theirs(cast))
        == [#(Auctioned(Outbid), body([id, 1139, 100, 500]), 100, [])]
    }
    store.AuctionRefused(refusal: auction.NotFound, ..) -> {
      assert house.credits(cast, house.theirs(cast)) == 5000
      assert letters(cast, house.theirs(cast)) == []
    }
    _ -> panic as "the bid stood first or found the auction gone"
  }
  assert auctions(cast) == []
  let assert [#(Auctioned(Won), _, 0, [_])] = letters(cast, other)
  let assert [#(Auctioned(Sold), _, 440, [])] = letters(cast, house.mine(cast))
  account_store_support.stop(cast.store)
}

pub fn deleting_a_seller_or_bidder_loses_only_their_own_side_test() -> Nil {
  use <- owned_test.run(60_000)
  let delete = fn(cast: Cast, who: house.Who) {
    account_store_support.ask(
      store: cast.store,
      request: db.deletion(account: cast.account, character_id: who.number),
    )
  }
  // A guild's leader is not deleted, and no auction of its changes.
  let cast = db.cast()
  let id = house.listed(cast, house.theirs(cast), 0, 100, 0)
  db.set_credits(
    store: cast.store,
    character_id: cast.mine,
    amount: guild_store_support.credits,
  )
  let founder =
    guild_store_support.founder(
      store: cast.store,
      account: cast.account,
      number: cast.mine,
    )
  let _guild =
    guild_store_support.founded(store: cast.store, founder:, name: "Iron Oak")
  let assert store.AuctionBidTaken(..) =
    house.ask(
      cast,
      house.bidding(
        cast,
        house.Who(..house.mine(cast), epoch: founder.epoch),
        id,
        100,
      ),
    )
  assert delete(cast, house.mine(cast))
    == store.ForSelect(store.Deleted(store.GuildLeaderRefused))
  assert auctions(cast) == [#(id, cast.theirs, cast.mine, 100)]
  account_store_support.stop(cast.store)

  // The seller goes and the leader's auction runs on; then the leader goes too.
  let cast = db.cast()
  let led = house.listed(cast, house.mine(cast), 0, 100, 0)
  let _unbid = house.listed(cast, house.mine(cast), 1, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), led, 100))
  assert delete(cast, house.mine(cast)) == db.deleted()
  assert auctions(cast) == [#(led, 0, cast.theirs, 100)]
    as "the unbid auction goes with its seller"
  assert delete(cast, house.theirs(cast)) == db.deleted()
  assert auctions(cast) == []
  account_store_support.stop(cast.store)

  // A seller gone: the winner still gets the item.
  let cast = db.cast()
  let id = house.listed(cast, house.mine(cast), 0, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  assert delete(cast, house.mine(cast)) == db.deleted()
  house.run_out(cast, id)
  let assert store.AuctionsSettled(ended: [_], ..) =
    house.ask(cast, house.settling(house.theirs(cast)))
  let assert [#(Auctioned(Won), _, 0, [_])] = letters(cast, house.theirs(cast))
  account_store_support.stop(cast.store)

  // A leader gone with time left: its bid is lost and the auction has none.
  let cast = db.cast()
  let id = house.listed(cast, house.mine(cast), 0, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  assert delete(cast, house.theirs(cast)) == db.deleted()
  assert auctions(cast) == [#(id, cast.mine, 0, 0)]
  account_store_support.stop(cast.store)

  // A winner gone after the end: the seller is still paid.
  let cast = db.cast()
  let id = house.listed(cast, house.mine(cast), 0, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  house.run_out(cast, id)
  assert delete(cast, house.theirs(cast)) == db.deleted()
  assert auctions(cast) == [#(id, cast.mine, 0, 100)]
  let assert store.AuctionsSettled(ended: [_], ..) =
    house.ask(cast, house.settling(house.mine(cast)))
  let assert [#(Auctioned(Sold), _, 88, [])] = letters(cast, house.mine(cast))
  assert auctions(cast) == []
  assert db.mailed_items(store: cast.store) == []
  account_store_support.stop(cast.store)
}

pub fn deletes_and_a_bid_on_shared_auctions_do_not_deadlock_test() -> Nil {
  use <- owned_test.run(60_000)
  // Two characters that each sell what the other leads are deleted at once.
  let cast = db.cast_with(pool_size: 8)
  let one = house.listed(cast, house.mine(cast), 0, 100, 0)
  let two = house.listed(cast, house.theirs(cast), 0, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), one, 100))
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.mine(cast), two, 100))
  let gate = holding_character(cast, house.mine(cast))
  let first =
    waiting(
      cast,
      db.deletion(account: cast.account, character_id: cast.mine),
      waiting: 1,
    )
  let second = process.new_subject()
  db.asked(
    store: cast.store,
    request: db.deletion(account: cast.account, character_id: cast.theirs),
    replies: second,
  )
  table_lock_support.release_lock(gate)
  assert account_race_support.answered(first) == db.deleted()
  assert account_race_support.answered(second) == db.deleted()
  assert auctions(cast) == []
  account_store_support.stop(cast.store)

  // A third bids while the seller's deletion holds the auction.
  let cast = db.cast_with(pool_size: 8)
  let other = third(cast)
  let id = house.listed(cast, house.mine(cast), 0, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  let gate = holding_auction(cast, id)
  let bid =
    waiting(
      cast,
      store.AuctionHouse(house.bidding(cast, other, id, 200)),
      waiting: 1,
    )
  let deleted = process.new_subject()
  db.asked(
    store: cast.store,
    request: db.deletion(account: cast.account, character_id: cast.mine),
    replies: deleted,
  )
  assert account_race_support.answered(deleted) == db.deleted()
  table_lock_support.release_lock(gate)
  let assert store.AuctionBidTaken(..) = answered(bid)
  assert auctions(cast) == [#(id, 0, other.number, 200)]
  account_store_support.stop(cast.store)

  // The bid meets the deletion of the leader it outbids.
  let cast = db.cast_with(pool_size: 8)
  let other = third(cast)
  let id = house.listed(cast, house.mine(cast), 0, 100, 0)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), id, 100))
  let gate = holding_character(cast, house.theirs(cast))
  let deleted =
    waiting(
      cast,
      db.deletion(account: cast.account, character_id: cast.theirs),
      waiting: 1,
    )
  let bid =
    waiting(
      cast,
      store.AuctionHouse(house.bidding(cast, other, id, 200)),
      waiting: 2,
    )
  table_lock_support.release_lock(gate)
  assert account_race_support.answered(deleted) == db.deleted()
  let assert store.AuctionBidTaken(..) = answered(bid)
  assert auctions(cast) == [#(id, cast.mine, other.number, 200)]
  account_store_support.stop(cast.store)
}

pub fn an_auction_write_committed_but_unanswered_counts_once_and_a_failed_post_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let item = house.held(cast, house.mine(cast), 0)
  let request =
    house.posting(cast, house.mine(cast), item:, min_bid: 111, buyout: 0)
  house.run(
    cast,
    "alter table \"character\".market_auction add constraint test_refuses check (min_bid <> 111)",
  )
  assert house.ask(cast, request)
    == store.AuctionConstraintRefused(constraint: "test_refuses")
  assert bags(cast, house.mine(cast)) == [item.item_guid]
  assert house.credits(cast, house.mine(cast)) == 5000
  assert auctions(cast) == []
  house.run(
    cast,
    "alter table \"character\".market_auction drop constraint test_refuses",
  )
  // The answer is never read.
  db.asked(
    store: cast.store,
    request: store.AuctionHouse(request),
    replies: process.new_subject(),
  )
  event_wait.until("the auction is made", fn() { auctions(cast) != [] })
  assert house.ask(cast, request) == store.AuctionNotHeld
    as "asked again, the item is no longer held"
  assert list.length(auctions(cast)) == 1
  assert house.credits(cast, house.mine(cast)) == 4900
  account_store_support.stop(cast.store)
}

/// Fills the character's inbox with the 200 mails it holds at most.
fn full_inbox(cast: Cast, who: house.Who, sender: house.Who) -> Nil {
  house.run(
    cast,
    "insert into \"character\".character_mail (recipient_id, sender_id, subject, body, sent_at, deliver_at, expires_at) select "
      <> int.to_string(who.number)
      <> ", "
      <> int.to_string(sender.number)
      <> ", 'x', 'y', now(), now(), now() + interval '30 days' from generate_series(1, 200)",
  )
}

/// What the inbox lists of the character's letter of this kind.
fn entry(
  cast: Cast,
  who: house.Who,
  kind: auction.LetterKind,
) -> mail_entry.MailEntry {
  let assert Ok(stored) =
    list.find(mails(cast, who), fn(sent) { sent.kind == Auctioned(kind) })
    as "the letter is listed past the cap"
  mail.entry_of(tables: character_tables.shared(), stored:, own_realm: 1)
}

pub fn auction_letters_compose_the_five_mails_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let other = third(cast)
  full_inbox(cast, house.mine(cast), house.theirs(cast))
  full_inbox(cast, house.theirs(cast), house.mine(cast))
  full_inbox(cast, other, house.mine(cast))
  // A sale by its end, after a bid that was outbid: won, sold and outbid.
  let sale = house.listed(cast, house.mine(cast), 0, 100, 1000)
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, house.theirs(cast), sale, 100))
  let assert store.AuctionBidTaken(..) =
    house.ask(cast, house.bidding(cast, other, sale, 200))
  house.run_out(cast, sale)
  let assert store.AuctionsSettled(..) =
    house.ask(cast, house.settling(house.mine(cast)))
  // One cancelled and one that ran out with no bid.
  let cancelled = house.listed(cast, house.mine(cast), 1, 100, 500)
  let assert store.AuctionCancelled(..) =
    house.ask(cast, house.cancelling(house.mine(cast), cancelled))
  let unsold = house.listed(cast, house.mine(cast), 2, 100, 0)
  house.run_out(cast, unsold)
  let assert store.AuctionsSettled(..) =
    house.ask(cast, house.settling(house.mine(cast)))
  list.each(
    [
      #(
        house.mine(cast),
        Sold,
        4,
        396_528,
        396_529,
        [sale, house.item, 200, 24],
        176,
        0,
      ),
      #(other, Won, 5, 396_530, 396_531, [sale, house.item, 200], 0, 1),
      #(
        house.theirs(cast),
        Outbid,
        6,
        396_532,
        396_533,
        [sale, house.item, 100, 200],
        100,
        0,
      ),
      #(
        house.mine(cast),
        Expired,
        7,
        396_534,
        396_535,
        [unsold, house.item, 100, 0],
        0,
        1,
      ),
      #(
        house.mine(cast),
        Cancelled,
        8,
        396_537,
        396_538,
        [cancelled, house.item, 100, 500],
        0,
        1,
      ),
    ],
    fn(row) {
      let #(who, kind, value, subject, text, numbers, gift, items) = row
      let sent = entry(cast, who, kind)
      assert sent.sender_type == 5
      assert sent.text_value == value
      assert sent.creature_id == 40_537
      assert sent.subject_text_id == subject
      assert sent.body_text_id == text
      assert sent.body == body(numbers)
      assert sent.gift_amount == gift
      assert list.length(sent.attachments) == items
    },
  )
  account_store_support.stop(cast.store)
}
