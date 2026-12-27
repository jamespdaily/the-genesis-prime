//// The player and the auctions the auction house's rule tests hold.

import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/item/reward_property
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import support/character_support
import support/character_tables
import support/item_builder
import support/market_support

pub const me = 5

pub const credits = 100_000

/// An armor piece the auction house takes; a vendor buys it for no copper.
pub const armor = 1139

pub fn tables() -> table_store.Tables {
  character_tables.shared()
}

/// The player of the tests: at an auctioneer, with 100,000 credits and the limits of 30.
pub fn player(items items: List(store.HeldItem)) -> auction.Player {
  auction.Player(
    character_id: store.character_id(number: me),
    account_id: store.AccountId(7),
    session_epoch: character_support.epoch(number: 3),
    credits:,
    items:,
    offered: set.new(),
    allowed: reward_property.item_allowances(
      tables: tables(),
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
      extra_realm_bank_slots: 0,
    ),
    listing_limit: 30,
    bid_limit: 30,
    auctioneer: True,
  )
}

/// A stack of `count` of the item in bag slot 3, holding `words`.
pub fn held(
  guid guid: Int,
  item item: Int,
  count count: Int,
  words words: store.ItemWords,
) -> store.HeldItem {
  item_builder.made(
    item_guid: guid,
    item2_id: Item2Id(item),
    stack: store.NewStack(location: 1, bag_index: 3, stack_count: count, words:),
  )
}

pub fn party(number: Int, name: String) -> store.Party {
  store.Party(character_id: store.character_id(number:), name:)
}

/// An auction of one armor piece, its price from 100 copper to 1,000 and 5,000 seconds left.
pub fn auction(
  auction_id auction_id: Int,
  seller seller: Option(store.Party),
  bidder bidder: Option(store.Party),
  current_bid current_bid: Int,
) -> store.ItemAuction {
  store.ItemAuction(
    auction_id:,
    seller:,
    bidder:,
    min_bid: 100,
    buyout: 1000,
    current_bid:,
    ends_in_ms: 5_000_000,
    item: store.MailedItem(
      item_guid: 900 + auction_id,
      item2_id: Item2Id(armor),
      stack_count: 1,
      words: store.plain_words,
    ),
  )
}

/// My auction no one has bid on.
pub fn mine(auction_id: Int) -> store.ItemAuction {
  auction(
    auction_id:,
    seller: Some(party(me, "Al")),
    bidder: None,
    current_bid: 0,
  )
}

pub fn held_nothing() -> auction.Held {
  auction.Held(items: [], credits:)
}

/// What the rule makes of the store's answer, at the moment 1,000 ms, of a player who holds
/// no item.
pub fn answered(
  state state: auction.State,
  asking asking: auction.Asking,
  answer answer: store.AuctionAnswer,
) -> auction.Left {
  answered_holding(state:, held: held_nothing(), asking:, answer:)
}

/// `answered` for a player who holds `held`.
pub fn answered_holding(
  state state: auction.State,
  held held: auction.Held,
  asking asking: auction.Asking,
  answer answer: store.AuctionAnswer,
) -> auction.Left {
  let assert Ok(left) =
    auction.answered(
      asking:,
      character_id: store.character_id(number: me),
      state:,
      held:,
      tables: tables(),
      now_ms: 1000,
      answer:,
    )
  left
}

pub fn ids(effects effects: List(commodity.Effect)) -> List(Int) {
  list.map(market_support.sent_frames(effects:), fn(sent) { sent.message_id })
}
