//// The auction house's rules (`genesis_prime/character/market/auction`,
//// `genesis_prime/platform/market/auction`) and how the ask table and the character's rule
//// carry them. Expected values come from these places.
//// - `MarketplaceLib.AuctionPostResult`: the codes of 0x06DD, 0x0560 and 0x0565.
//// - `0x1406198c0`, `0x14041cc50`: what may be auctioned: an item the player may give away,
////   not soulbound, whose row the auction house takes, with no time limit.
//// - `0x140761170`, the client's limits: at most 6 filters and 10 item ids, sort 0 to 3; an
////   auction lasts GameFormula 1074 datafloat0 (7) days and the seller's fee is GameFormula
////   1075 dataint0 (12) percent.
//// - `GameFormula.1049`: listing costs a quarter of what a vendor pays for the item, at least
////   100 copper, for each item of the stack.
//// - The window's rule: a bid is at least the minimum and above the current bid, with no
////   increment, and at most the buyout.
//// - `opcode.0x7ea`: a click on an auctioneer carries kind 76.
//// - `opcode.0x3ed`: the client asks its own auctions after a play from character select, and in
////   the recorded sittings not after a change of world.
//// - `MarketplaceListings.lua` lines 654, 680 and 699: the client removes a row on 0x0560 of a
////   bought auction and on 0x0562, and adds what 0x055F names, so a push told late or lower
////   must not be sent.
//// - The design: a lost answer to a post, a bid or a cancel ends the connection; a lost
////   settlement or search does not, and a settlement is asked again in a minute, a guess.
//// The items are the client's: 1139 (armor), 91285 (a vendor pays 100,000 copper), 14993
//// (1,329 copper), 92526 (a vendor pays 0 copper), 3908 (a commodity) and 11539 (bound on
//// pickup, a vendor pays 1 copper).

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, NoAnswerInTime,
}
import genesis_prime/character/character_out.{Ask, MovesDeadline, OfAuction}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings
import genesis_prime/character/chat/chat
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction.{Auctioneer, Opens}
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/message as character_message
import genesis_prime/data/message/auction_asked
import genesis_prime/data/message/auction_filter
import genesis_prime/data/message/auction_filter_level.{AuctionFilterLevel}
import genesis_prime/data/message/auction_post_result
import genesis_prime/data/message/client_request
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/item_auction_bid.{ItemAuctionBid}
import genesis_prime/data/message/item_auction_bid_posted
import genesis_prime/data/message/item_auction_bid_result
import genesis_prime/data/message/item_auction_cancel.{ItemAuctionCancel}
import genesis_prime/data/message/item_auction_cancel_result
import genesis_prime/data/message/item_auction_expired
import genesis_prime/data/message/item_auction_outbid
import genesis_prime/data/message/item_auction_post.{ItemAuctionPost}
import genesis_prime/data/message/item_auction_post_result
import genesis_prime/data/message/item_auction_search.{
  type ItemAuctionSearch, ItemAuctionSearch,
}
import genesis_prime/data/message/item_auction_search_results
import genesis_prime/data/message/item_auction_won
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/own_auctions_request
import genesis_prime/data/message/owned_item_auctions
import genesis_prime/platform/market/auction as terms
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/unit/player_faction.{Exile}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import support/auction_rule_support as house
import support/character_rule_driver_support as driver
import support/facts_support
import support/mail_support
import support/market_support
import support/trainer_support as trainers
import tools/owned_test

/// The kind the client sends for an auctioneer.
const auction_kind = 76

const auctioneer_creature = 45_058

const banker_creature = 18_838

fn plain(guid: Int, item: Int, count: Int) -> store.HeldItem {
  house.held(guid:, item:, count:, words: store.plain_words)
}

fn click(creature_id creature_id: Int) -> interaction.Taken {
  trainers.taken(
    player: trainers.player(faction: Exile, level: 10),
    picture: trainers.picture_hostile(
      creature_id:,
      gap: 1.0,
      alive: True,
      hostile: trainers.friendly,
    ),
    unit_id: trainers.unit,
    kind: auction_kind,
    logged: set.new(),
  )
}

pub fn auction_window_opens_for_kind_76_test() -> Nil {
  use <- owned_test.run(60_000)
  let taken = click(creature_id: auctioneer_creature)
  assert taken.window == Opens(opened: Auctioneer(unit_id: trainers.unit))
  assert taken.effects == [] as "the client opens its own window"
  assert click(creature_id: banker_creature).window
    != Opens(opened: Auctioneer(unit_id: trainers.unit))
    as "a creature without the flag is no auctioneer"
}

fn post(
  guid guid: Int,
  min_bid min_bid: Int,
  buyout buyout: Int,
) -> auction_asked.AuctionAsked {
  auction_asked.ItemAuctionPost(ItemAuctionPost(
    item_guid: guid,
    min_bid:,
    buyout:,
  ))
}

fn planned(
  asked asked: auction_asked.AuctionAsked,
  player player: auction.Player,
) -> auction.Planned {
  auction.asked(asked:, player:, tables: house.tables())
}

/// The effects of a request the rule answers itself.
fn settled(planned: auction.Planned) -> List(commodity.Effect) {
  let assert auction.Settled(effects:) = planned
    as "the rule answers the request without the store"
  effects
}

/// What `read` takes of each frame of the message among these effects.
fn results(
  effects: List(commodity.Effect),
  message_id: Int,
  decode: fn(BitArray) -> Result(message, error),
  read: fn(message) -> result,
) -> List(result) {
  market_support.sent_frames(effects:)
  |> bot_frames.decoded(message_id, decode)
  |> list.map(read)
}

fn post_results(effects: List(commodity.Effect)) {
  results(
    effects,
    item_auction_post_result.message_id,
    item_auction_post_result.decode,
    fn(sent) { sent.result },
  )
}

fn bid_results(effects: List(commodity.Effect)) {
  results(
    effects,
    item_auction_bid_result.message_id,
    item_auction_bid_result.decode,
    fn(sent) { sent.result },
  )
}

fn cancel_results(effects: List(commodity.Effect)) {
  results(
    effects,
    item_auction_cancel_result.message_id,
    item_auction_cancel_result.decode,
    fn(sent) { sent.result },
  )
}

/// The highest price the auction house takes, 2^53 - 1: the server's choice, the largest whole
/// number the client's Lua holds exactly.
const most_price = 9_007_199_254_740_991

pub fn auction_post_refusals_test() -> Nil {
  use <- owned_test.run(60_000)
  let item = plain(11, house.armor, 1)
  let holding = fn(held) { house.player(items: [held]) }
  let rows = [
    #(
      "no auctioneer's window",
      auction.Player(..holding(item), auctioneer: False),
      post(11, 100, 0),
      auction_post_result.NotReady,
    ),
    #(
      "a guid the player does not hold",
      holding(item),
      post(12, 100, 0),
      auction_post_result.ItemBadId,
    ),
    #(
      "a commodity",
      holding(plain(11, 3908, 5)),
      post(11, 100, 0),
      auction_post_result.ItemBadId,
    ),
    #(
      "an item bound on pickup",
      holding(plain(11, 11_539, 1)),
      post(11, 100, 0),
      auction_post_result.ItemBadId,
    ),
    #(
      "a soulbound item",
      holding(house.held(
        guid: 11,
        item: house.armor,
        count: 1,
        words: store.ItemWords(..store.plain_words, item_flags: 1),
      )),
      post(11, 100, 0),
      auction_post_result.ItemBadId,
    ),
    #(
      "a damaged item, which the client refuses itself (`0x140569f10`)",
      holding(house.held(
        guid: 11,
        item: house.armor,
        count: 1,
        words: store.ItemWords(..store.plain_words, durability_lost: 1),
      )),
      post(11, 100, 0),
      auction_post_result.ItemBadId,
    ),
    #(
      "an item with a time limit",
      holding(house.held(
        guid: 11,
        item: house.armor,
        count: 1,
        words: store.ItemWords(
          ..store.plain_words,
          expires_at_unix_ms: Some(2_000_000_000_000),
        ),
      )),
      post(11, 100, 0),
      auction_post_result.ItemBadId,
    ),
    #(
      "an item offered in a trade",
      auction.Player(..holding(item), offered: set.from_list([11])),
      post(11, 100, 0),
      auction_post_result.ItemBadId,
    ),
    #(
      "an item in the bank",
      holding(store.HeldItem(..item, location: 2)),
      post(11, 100, 0),
      auction_post_result.ItemBadId,
    ),
    #(
      "a minimum over the highest price",
      holding(item),
      post(11, most_price + 1, 0),
      auction_post_result.BidTooHigh,
    ),
    #(
      "a buyout over the highest price",
      holding(item),
      post(11, 100, most_price + 1),
      auction_post_result.BidTooHigh,
    ),
    #(
      "too little to pay for the listing",
      auction.Player(..holding(item), credits: 99),
      post(11, 100, 0),
      auction_post_result.NotEnoughCash,
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, player, asked, result) = row
    assert post_results(settled(planned(asked:, player:))) == [result] as what
  })
  // The client sends neither, so each is logged.
  list.each([post(11, 0, 0), post(11, 200, 100)], fn(asked) {
    let effects = settled(planned(asked:, player: holding(item)))
    let assert [commodity.Log(level: LogWarning, ..), commodity.Send(..)] =
      effects
    assert post_results(effects) == [auction_post_result.DbFailure]
  })
  // The 31st listing: the store counts them under its lock.
  assert terms.post(listed: 29, limit: 30) == Ok(Nil)
  assert terms.post(listed: 30, limit: 30) == Error(terms.TooManyListings)
  let left =
    house.answered(
      state: auction.new(),
      asking: auction.Posting(item:, min_bid: 100, buyout: 0),
      answer: store.AuctionRefused(
        refusal: terms.TooManyListings,
        auction: None,
      ),
    )
  assert post_results(left.effects) == [auction_post_result.TooManyOrders]
  // A post that stands asks the store with the fee, the limit and the time it lasts.
  let assert auction.Ask(
    request: store.PostAuction(
      listing: store.NewAuction(
        min_bid: 100,
        buyout: 1000,
        fee:,
        listing_limit: 30,
        lifetime_seconds: 604_800,
        ..,
      ),
      ..,
    ),
    ..,
  ) = planned(asked: post(11, 100, 1000), player: holding(item))
  assert fee == auction.listing_cost(tables: house.tables(), item:)
  // The highest price stands, whatever a purse holds.
  let assert auction.Ask(
    request: store.PostAuction(
      listing: store.NewAuction(min_bid:, buyout:, ..),
      ..,
    ),
    ..,
  ) = planned(asked: post(11, most_price, most_price), player: holding(item))
    as "a post at the highest price is asked of the store"
  assert min_bid == most_price && buyout == most_price
}

pub fn listing_cost_is_a_quarter_of_the_value_at_least_100_per_item_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("a vendor pays 100,000", 91_285, 1, 25_000),
      #("for each item of the stack", 91_285, 3, 75_000),
      #("a quarter of 1,329, cut to a whole number", 14_993, 2, 664),
      #("a quarter under the minimum", 11_539, 5, 500),
      #("a vendor pays nothing for a row that names a currency", 92_526, 4, 400),
    ],
    fn(row) {
      let #(what, item, count, cost) = row
      assert auction.listing_cost(
          tables: house.tables(),
          item: plain(11, item, count),
        )
        == cost
        as what
    },
  )
}

/// An auction of seller 2, led by 3 at 200, from 100 with a buyout of 1,000.
fn standing() -> terms.Standing {
  terms.Standing(
    seller: 2,
    bidder: 3,
    min_bid: 100,
    buyout: 1000,
    current_bid: 200,
    ends_in_ms: 5000,
  )
}

fn bid_asked(
  auction_id auction_id: Int,
  bid bid: Int,
) -> auction_asked.AuctionAsked {
  auction_asked.ItemAuctionBid(ItemAuctionBid(
    auction_id:,
    item_id: house.armor,
    bid:,
  ))
}

pub fn auction_bid_refusals_test() -> Nil {
  use <- owned_test.run(60_000)
  let unled = terms.Standing(..standing(), bidder: 0, current_bid: 0)
  let ended = terms.Standing(..standing(), ends_in_ms: 0)
  let orphan = terms.Standing(..standing(), seller: 0)
  let accepted = fn(buys, cost, returned) {
    Ok(terms.Accepted(buys:, cost:, returned:))
  }
  list.each(
    [
      #("below the minimum", unled, 1, 99, 1000, 0, Error(terms.BidTooLow)),
      #("the minimum", unled, 1, 100, 1000, 0, accepted(False, 100, 0)),
      #(
        "equal to the current bid",
        standing(),
        1,
        200,
        1000,
        0,
        Error(terms.BidTooLow),
      ),
      #("one above it", standing(), 1, 201, 1000, 0, accepted(False, 201, 200)),
      #(
        "over the buyout",
        standing(),
        1,
        1001,
        2000,
        0,
        Error(terms.BidTooHigh),
      ),
      #(
        "the seller's own",
        standing(),
        2,
        300,
        1000,
        0,
        Error(terms.OwnAuction),
      ),
      #(
        "the leader again",
        standing(),
        3,
        300,
        1000,
        0,
        Error(terms.AlreadyHasBid),
      ),
      #("the leader buys", standing(), 3, 1000, 800, 0, accepted(True, 800, 0)),
      #(
        "a 31st led auction",
        standing(),
        1,
        300,
        1000,
        30,
        Error(terms.TooManyBids),
      ),
      #(
        "a buyout while leading 30",
        standing(),
        1,
        1000,
        1000,
        30,
        accepted(True, 1000, 200),
      ),
      #("no cash", standing(), 1, 201, 200, 0, Error(terms.NotEnoughCash)),
      #("ran out", ended, 1, 300, 1000, 0, Error(terms.NotFound)),
      #("the seller deleted", orphan, 1, 300, 1000, 0, Error(terms.NotFound)),
      #(
        "the leader buys, the seller deleted",
        orphan,
        3,
        1000,
        800,
        0,
        Error(terms.NotFound),
      ),
    ],
    fn(row) {
      let #(what, standing, bidder, amount, credits, led, expected) = row
      assert terms.bid(
          standing:,
          bidder:,
          amount:,
          credits:,
          led:,
          led_limit: 30,
        )
        == expected
        as what
    },
  )
  // What the rule answers itself, and the codes of what the store decides.
  let someone = house.player(items: [])
  list.each(
    [
      #(
        "an id over 32 bits",
        someone,
        bid_asked(2_147_483_648, 100),
        auction_post_result.NotFound,
      ),
      #(
        "no window",
        auction.Player(..someone, auctioneer: False),
        bid_asked(4, 100),
        auction_post_result.NotReady,
      ),
      #(
        "more than the highest price",
        someone,
        bid_asked(4, most_price + 1),
        auction_post_result.BidTooHigh,
      ),
      #("nothing", someone, bid_asked(4, 0), auction_post_result.DbFailure),
    ],
    fn(row) {
      let #(what, player, asked, result) = row
      assert bid_results(settled(planned(asked:, player:))) == [result] as what
    },
  )
  let assert auction.Ask(request: store.BidOnAuction(bid:, ..), ..) =
    planned(asked: bid_asked(4, most_price), player: someone)
    as "a bid at the highest price is asked of the store"
  assert bid == most_price
  list.each(
    [
      #(terms.NotFound, auction_post_result.NotFound),
      #(terms.OwnAuction, auction_post_result.OwnItem),
      #(terms.AlreadyHasBid, auction_post_result.AlreadyHasBid),
      #(terms.BidTooHigh, auction_post_result.BidTooHigh),
      #(terms.BidTooLow, auction_post_result.BidTooLow),
      #(terms.TooManyBids, auction_post_result.TooManyBids),
      #(terms.NotEnoughCash, auction_post_result.NotEnoughCash),
    ],
    fn(row) {
      let #(refusal, result) = row
      let left =
        house.answered(
          state: auction.new(),
          asking: auction.Bidding(auction_id: 4, item_id: house.armor),
          answer: store.AuctionRefused(refusal:, auction: None),
        )
      assert bid_results(left.effects) == [result]
    },
  )
}

fn search() -> ItemAuctionSearch {
  ItemAuctionSearch(
    family_id: 1,
    category_id: 0,
    type_id: 0,
    item_ids: [],
    filters: [],
    flags: 0,
    sort: 0,
    sort_property: 0,
    page: 2,
  )
}

pub fn auction_search_refuses_more_than_6_filters_or_10_ids_test() -> Nil {
  use <- owned_test.run(60_000)
  let level = auction_filter.Level(AuctionFilterLevel(minimum: 1, maximum: 50))
  let by_ids = fn(count) {
    ItemAuctionSearch(
      ..search(),
      family_id: 0,
      item_ids: list.repeat(house.armor, count),
    )
  }
  let filtered = fn(count) {
    ItemAuctionSearch(..search(), filters: list.repeat(level, count))
  }
  let ask = fn(sent) {
    planned(
      asked: auction_asked.ItemAuctionSearch(sent),
      player: house.player(items: []),
    )
  }
  list.each([by_ids(10), filtered(6)], fn(sent) {
    let assert auction.Ask(
      request: store.SearchAuctions(..),
      asking: auction.Searching(page: 2),
    ) = ask(sent)
  })
  list.each(
    [
      #("11 item ids", by_ids(11)),
      #("7 filters", filtered(7)),
      #("two ways to select", ItemAuctionSearch(..search(), type_id: 19)),
      #("no way to select", ItemAuctionSearch(..search(), family_id: 0)),
      #("a sort the client has not", ItemAuctionSearch(..search(), sort: 4)),
    ],
    fn(row) {
      let #(what, sent) = row
      let effects = settled(ask(sent))
      let assert [commodity.Log(level: LogWarning, ..), commodity.Send(..)] =
        effects
        as what
      let assert [found] =
        bot_frames.decoded(
          market_support.sent_frames(effects:),
          item_auction_search_results.message_id,
          item_auction_search_results.decode,
        )
      assert found.total == 0 && found.page == 2 && found.auctions == [] as what
    },
  )
}

/// The client's auction request as the unit forwards it.
fn from_client(
  seq seq: Int,
  asked asked: auction_asked.AuctionAsked,
) -> character_message.Message {
  character_message.Forwarded(
    seq:,
    intent: intent_character.AfterUnit(client_request.Auction(asked:)),
    facts: facts_support.none(),
  )
}

fn step(
  state: character.State,
  rules: character_settings.Rules,
  message: character_message.Message,
) -> #(character.State, List(character_out.Out)) {
  character_rule.step(state:, rules:, now: world_entry_support.now(), message:)
}

fn own_auctions_asked() -> auction_asked.AuctionAsked {
  auction_asked.OwnAuctionsRequest(own_auctions_request.OwnAuctionsRequest)
}

fn store_says(answer: store.AuctionAnswer) -> character_message.Message {
  character_message.Answered(
    outcome: Answered(answer: store.ForAuctionHouse(answer:)),
  )
}

fn timer() -> character_message.Message {
  character_message.Timer(timer: character_message.AuctionTimer)
}

/// The ids of the frames these outs write to the link.
fn written(outs: List(character_out.Out)) -> List(Int) {
  list.map(driver.all_frames(outs:), fn(sent) { sent.message_id })
}

/// The moves of the auction's end timer among these outs.
fn moves(outs: List(character_out.Out)) {
  list.filter_map(outs, fn(out) {
    case out {
      MovesDeadline(timer: OfAuction, move:) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

pub fn an_ended_auction_is_settled_at_world_entry_and_by_the_timer_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let number = store.character_id_number(player.character.character_id)
  // After a play from character select the client asks its own auctions: what ran out is
  // settled first.
  let #(state, outs) =
    step(player.character, rules, from_client(1, own_auctions_asked()))
  let assert [
    Ask(request: store.AuctionHouse(request: store.SettleAuctions(..)), ..),
  ] = outs
  let unsold =
    house.auction(
      auction_id: 4,
      seller: Some(house.party(number, "Al")),
      bidder: None,
      current_bid: 0,
    )
  let waiting = store.ItemAuction(..unsold, auction_id: 5)
  let #(state, outs) =
    step(
      state,
      rules,
      store_says(store.AuctionsSettled(
        ended: [unsold],
        auctions: [waiting],
        next_end_in_ms: Some(5000),
      )),
    )
  assert written(outs)
    == [owned_item_auctions.message_id, item_auction_expired.message_id]
  assert mail_support.settled(outs:) == [1]
  let assert [deadline_timer.StartDeadlineTimer(..)] = moves(outs)
    as "the timer is set for the next end"
  // The timer rings: the store settles again, with no request of the client's.
  let #(state, outs) = step(state, rules, timer())
  let assert [
    Ask(request: store.AuctionHouse(request: store.SettleAuctions(..)), ..),
  ] = outs
  let #(_, outs) =
    step(
      state,
      rules,
      store_says(store.AuctionsSettled(
        ended: [waiting],
        auctions: [],
        next_end_in_ms: None,
      )),
    )
  assert written(outs) == [item_auction_expired.message_id]
  assert moves(outs) == []
}

fn kind(asking: auction.Asking, seq: Option(Int)) -> character_ask.Kind {
  character_ask.Auctioning(
    asking:,
    intent: option.map(seq, fn(seq) { #(seq, facts_support.none()) }),
  )
}

pub fn a_lost_write_answer_ends_the_connection_and_a_lost_read_is_asked_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let lost = [NoAnswerInTime, EndedBeforeAnswer]
  list.each(
    [
      auction.Posting(item: plain(11, house.armor, 1), min_bid: 100, buyout: 0),
      auction.Bidding(auction_id: 4, item_id: house.armor),
      auction.Cancelling(auction_id: 4, item_id: house.armor),
    ],
    fn(asking) {
      list.each(lost, fn(outcome) {
        let assert character_ask.Ended(character_ask.Lost(..)) =
          character_ask.next(kind: kind(asking, Some(1)), outcome:)
        Nil
      })
    },
  )
  list.each(
    [
      kind(auction.SettlingDue, None),
      kind(auction.Listing, Some(1)),
      kind(auction.Searching(page: 0), Some(1)),
    ],
    fn(kind) {
      list.each(lost, fn(outcome) {
        let assert character_ask.ReadStore(character_ask.ForMarket(
          character_ask.AuctionUnanswered(..),
        )) = character_ask.next(kind:, outcome:)
        Nil
      })
    },
  )
  // Through the character's rule: a cancel with no answer ends the connection.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let cancel =
    auction_asked.ItemAuctionCancel(ItemAuctionCancel(
      auction_id: 4,
      item_id: house.armor,
    ))
  let #(state, outs) = step(player.character, rules, from_client(1, cancel))
  let assert [
    Ask(request: store.AuctionHouse(request: store.CancelAuction(..)), ..),
  ] = outs
  let #(_, outs) =
    step(state, rules, character_message.Answered(outcome: NoAnswerInTime))
  assert driver.ends(outs:)
  // The list asked for with no answer: the player plays on, and the timer asks again.
  let #(state, outs) =
    step(player.character, rules, from_client(1, own_auctions_asked()))
  let assert [Ask(..)] = outs
  let #(state, outs) =
    step(state, rules, character_message.Answered(outcome: NoAnswerInTime))
  assert !driver.ends(outs:)
  assert mail_support.settled(outs:) == [1]
  assert state.asking == None
  let assert [deadline_timer.StartDeadlineTimer(..)] = moves(outs)
  let #(state, outs) = step(state, rules, timer())
  let assert [
    Ask(request: store.AuctionHouse(request: store.SettleAuctions(..)), ..),
  ] = outs
  // The first may have committed, so the list is sent whole and the mail is listed.
  let #(_, outs) =
    step(
      state,
      rules,
      store_says(store.AuctionsSettled(
        ended: [],
        auctions: [],
        next_end_in_ms: None,
      )),
    )
  assert written(outs) == [owned_item_auctions.message_id]
}

/// The auction with another player's bid on it.
fn led(auction: store.ItemAuction, current_bid: Int) -> store.ItemAuction {
  store.ItemAuction(..auction, bidder: Some(house.party(9, "Cy")), current_bid:)
}

/// The auction house of a client that was sent `auctions` as its own.
fn shown_the_list(auctions: List(store.ItemAuction)) -> auction.State {
  house.answered(
    state: auction.new(),
    asking: auction.Listing,
    answer: store.AuctionsSettled(ended: [], auctions:, next_end_in_ms: None),
  ).state
}

/// What the rule tells another character among these effects, and that mail came.
fn told_others(effects: List(commodity.Effect)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      commodity.Chat(effect: chat.TellWatched(tell:, ..)) -> Ok(tell)
      _ -> Error(Nil)
    }
  })
}

fn pushes(effects: List(commodity.Effect)) -> List(chat_tell.AuctionPush) {
  list.filter_map(told_others(effects), fn(tell) {
    case tell {
      chat_tell.Auctioned(push, _) -> Ok(push)
      _ -> Error(Nil)
    }
  })
}

pub fn auction_answers_send_the_clients_frames_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  // A buyout: the purse, the result, then the won push; the seller and the outbid leader are
  // told, each with its mail.
  let bought =
    store.ItemAuction(
      ..house.auction(
        auction_id: 4,
        seller: Some(house.party(8, "Bo")),
        bidder: None,
        current_bid: 1000,
      ),
      ends_in_ms: 5000,
    )
  let left =
    house.answered(
      state: auction.new(),
      asking: auction.Bidding(auction_id: 4, item_id: house.armor),
      answer: store.AuctionBidTaken(
        auction: bought,
        credits: 99_000,
        bought: True,
        outbid: Some(house.party(9, "Cy")),
        next_end_in_ms: None,
      ),
    )
  assert house.ids(left.effects)
    == [
      currency_changed.message_id,
      item_auction_bid_result.message_id,
      item_auction_won.message_id,
    ]
  assert list.contains(left.effects, commodity.ListMail)
  assert left.held.credits == 99_000
  assert pushes(left.effects) == [chat_tell.Won, chat_tell.Outbid]
  assert list.count(told_others(left.effects), fn(tell) {
      tell == chat_tell.MailWaiting
    })
    == 2
  // A post: the item leaves, the fee is paid, then the result.
  let item = plain(11, house.armor, 1)
  let left =
    house.answered_holding(
      state: auction.new(),
      held: auction.Held(items: [item], credits: 100_000),
      asking: auction.Posting(item:, min_bid: 100, buyout: 1000),
      answer: store.AuctionPosted(
        auction: house.mine(4),
        credits: 99_900,
        next_end_in_ms: Some(5000),
      ),
    )
  assert house.ids(left.effects)
    == [
      item_removed.message_id,
      currency_changed.message_id,
      item_auction_post_result.message_id,
    ]
  assert left.held == auction.Held(items: [], credits: 99_900)
  // A cancel: the result, and the mail that brings the item back.
  let left =
    house.answered(
      state: shown_the_list([house.mine(4)]),
      asking: auction.Cancelling(auction_id: 4, item_id: house.armor),
      answer: store.AuctionCancelled(
        auction: house.mine(4),
        next_end_in_ms: None,
      ),
    )
  assert house.ids(left.effects) == [item_auction_cancel_result.message_id]
  assert cancel_results(left.effects) == [auction_post_result.PostOk]
  assert list.contains(left.effects, commodity.ListMail)
  // Another player's bid is sent only when it raises what the list shows.
  let state = shown_the_list([led(house.mine(4), 200)])
  let record = fn(auction) { auction.record(auction:, tables: house.tables()) }
  let told = fn(state, push, auction) {
    let #(state, effects) =
      auction.told(state:, push:, auction: record(auction))
    #(state, house.ids(effects))
  }
  assert told(state, chat_tell.BidPosted, led(house.mine(4), 150)).1 == []
  assert told(state, chat_tell.BidPosted, led(house.mine(4), 200)).1 == []
  assert told(state, chat_tell.BidPosted, led(house.mine(5), 500)).1 == []
    as "an auction the list does not hold"
  let #(raised, sent) =
    told(state, chat_tell.BidPosted, led(house.mine(4), 300))
  assert sent == [item_auction_bid_posted.message_id]
  assert told(raised, chat_tell.BidPosted, led(house.mine(4), 250)).1 == []
    as "a bid told after a higher one"
  assert told(state, chat_tell.Outbid, led(house.mine(4), 300)).1
    == [item_auction_outbid.message_id]
  assert told(state, chat_tell.Won, led(house.mine(4), 1000)).1
    == [item_auction_won.message_id]
  // An auction the list holds that a settlement no longer names was told of by a push the
  // player missed: the list is sent whole, and the mail.
  list.each(
    [
      #("the timer's settlement", auction.SettlingDue),
      #("the client's own request", auction.Listing),
    ],
    fn(row) {
      let #(what, asking) = row
      let left =
        house.answered(
          state:,
          asking:,
          answer: store.AuctionsSettled(
            ended: [],
            auctions: [],
            next_end_in_ms: None,
          ),
        )
      assert house.ids(left.effects) == [owned_item_auctions.message_id] as what
      assert list.contains(left.effects, commodity.ListMail) as what
    },
  )
}

pub fn a_join_from_inside_the_world_settles_and_sends_the_whole_auction_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, _) = driver.a_medic_at(level: 3)
  // A play from character select: the client asks its own auctions, so the server does not.
  assert auction.timer_started(state: player.character.auction, now_ms: 0) == []
  let number = store.character_id_number(player.character.character_id)
  let running =
    house.auction(
      auction_id: 4,
      seller: Some(house.party(number, "Al")),
      bidder: None,
      current_bid: 0,
    )
  let before =
    house.answered(
      state: auction.new(),
      asking: auction.Listing,
      answer: store.AuctionsSettled(
        ended: [],
        auctions: [running],
        next_end_in_ms: Some(5000),
      ),
    ).state
  let #(joined, _, _) =
    world_entry_support.rejoined(
      character: character.State(..player.character, auction: before),
      entered: player.unit,
    )
  assert auction.timer_started(state: joined.auction, now_ms: 0)
    == [deadline_timer.StartDeadlineTimer(after_ms: 0)]
    as "no 0x03ED comes, so the settlement is due at once"
  let rules =
    world_entry_support.character_rules(
      character: joined,
      tables: house.tables(),
    )
  let mail_listed =
    character.State(
      ..joined,
      mail: mail.Listed(own_realm: mail_support.realm(), mails: []),
    )
  let #(state, outs) = step(mail_listed, rules, timer())
  let assert [
    Ask(
      request: store.AuctionHouse(request: store.SettleAuctions(..)),
      kind: character_ask.Auctioning(asking: auction.Listing, intent: None),
    ),
  ] = outs
    as "the whole list is asked"
  let #(state, outs) =
    step(
      state,
      rules,
      store_says(store.AuctionsSettled(
        ended: [],
        auctions: [running],
        next_end_in_ms: Some(5000),
      )),
    )
  assert written(outs) == [owned_item_auctions.message_id]
  assert moves(outs) == [deadline_timer.StartDeadlineTimer(after_ms: 5000)]
  assert !mail_support.asks_the_mail(outs:) as "the entry lists the mail itself"
  let #(_, outs) =
    step(
      state,
      rules,
      character_message.Told(tell: chat_tell.Auctioned(
        chat_tell.BidPosted,
        auction.record(auction: led(running, 300), tables: house.tables()),
      )),
    )
  assert written(outs) == [item_auction_bid_posted.message_id]
}
