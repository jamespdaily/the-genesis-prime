//// The item auction's requests on the real store, as its store tests make them.

import genesis_prime/platform/store/store
import gleam/int
import platform/store/account_store_support
import support/chat_store_support
import support/mail_store_support.{type Cast} as db

/// The item the tests list: an auctionable armor piece.
pub const item = 1139

/// An auction's time: 7 days.
pub const lifetime_seconds = 604_800

pub const fee = 100

/// A character of the auction, with what its requests carry.
pub type Who {
  Who(account: store.AccountId, number: Int, epoch: store.SessionEpoch)
}

pub fn mine(cast: Cast) -> Who {
  Who(cast.account, cast.mine, cast.epoch)
}

pub fn theirs(cast: Cast) -> Who {
  Who(cast.account, cast.theirs, cast.their_epoch)
}

pub fn login(cast: Cast, number: Int) -> store.SessionEpoch {
  account_store_support.login_epoch(
    store: cast.store,
    account: cast.account,
    character_id: store.character_id(number),
  )
}

pub fn facts() -> store.AuctionFacts {
  store.AuctionFacts(
    family: 1,
    category: 3,
    item_type: 19,
    quality: 3,
    item_level: 25,
    race_mask: 0,
    class_mask: 0,
    faction_id: 0,
    required_level: 25,
    proficiency_mask: 0,
    rune_types: [],
    properties: [],
  )
}

pub fn credits(cast: Cast, who: Who) -> Int {
  db.credits_of(store: cast.store, character_id: who.number)
}

/// A stack of one of the item in the character's bag slot `slot`.
pub fn held(cast: Cast, who: Who, slot: Int) -> store.HeldItem {
  db.give_item(
    store: cast.store,
    character_id: who.number,
    item2_id: item,
    bag_index: slot,
    stack_count: 1,
  )
}

/// The post of the held stack at the prices, by a character holding what the database holds.
pub fn posting(
  cast: Cast,
  who: Who,
  item item: store.HeldItem,
  min_bid min_bid: Int,
  buyout buyout: Int,
) -> store.AuctionRequest {
  store.PostAuction(
    account_id: who.account,
    character_id: store.character_id(who.number),
    session_epoch: who.epoch,
    listing: store.NewAuction(
      item:,
      min_bid:,
      buyout:,
      fee:,
      credits_held: credits(cast, who),
      listing_limit: 30,
      lifetime_seconds:,
      facts: facts(),
    ),
  )
}

pub fn bidding(
  cast: Cast,
  who: Who,
  auction_id: Int,
  bid: Int,
) -> store.AuctionRequest {
  store.BidOnAuction(
    account_id: who.account,
    character_id: store.character_id(who.number),
    session_epoch: who.epoch,
    auction_id:,
    bid:,
    credits_held: credits(cast, who),
    bid_limit: 30,
    rake_percent: 12,
  )
}

pub fn cancelling(who: Who, auction_id: Int) -> store.AuctionRequest {
  store.CancelAuction(
    account_id: who.account,
    character_id: store.character_id(who.number),
    session_epoch: who.epoch,
    auction_id:,
  )
}

pub fn settling(who: Who) -> store.AuctionRequest {
  store.SettleAuctions(
    account_id: who.account,
    character_id: store.character_id(who.number),
    session_epoch: who.epoch,
    rake_percent: 12,
  )
}

pub fn ask(cast: Cast, request: store.AuctionRequest) -> store.AuctionAnswer {
  let assert store.ForAuctionHouse(answer) =
    account_store_support.ask(
      store: cast.store,
      request: store.AuctionHouse(request:),
    )
    as "an auction request is answered with the auction house's answer"
  answer
}

/// The id of the auction of a new stack in the bag slot `slot`, posted by the character.
pub fn listed(
  cast: Cast,
  who: Who,
  slot: Int,
  min_bid: Int,
  buyout: Int,
) -> Int {
  let item = held(cast, who, slot)
  let assert store.AuctionPosted(auction:, ..) =
    ask(cast, posting(cast, who, item:, min_bid:, buyout:))
    as "the post stands"
  auction.auction_id
}

pub fn run(cast: Cast, sql: String) -> Nil {
  chat_store_support.run(store: cast.store, sql:)
}

/// The auction's time made a day past.
pub fn run_out(cast: Cast, auction_id: Int) -> Nil {
  run(
    cast,
    "update \"character\".market_auction set listed_at = now() - interval '8 days', ends_at = now() - interval '1 day' where auction_id = "
      <> int.to_string(auction_id),
  )
}
