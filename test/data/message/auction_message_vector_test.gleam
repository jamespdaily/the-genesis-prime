//// The item auction's messages against the client's own readers and writers. Expected values
//// come from these places.
//// - `0x14009a7d0`: the search 0x07DC is three 14-bit ids (family, category, type), a 32-bit
////   count of 32-bit item ids, a 32-bit count of filters, the flags (32), the sort (3), the
////   sort's property (8) and the page (32).
//// - `0x14009a620`: a filter is its 3-bit kind, then: 0 and 1, a property id (8) and a float
////   (32); 2, two levels (32 each); 3, two qualities (4 each); 4, a rune type (5) and a count
////   (32); 5, a price (64); 6, race, class and faction (14 each) and a level (32).
//// - `opcode.0x94`: the item id (18) and the auction id (64). `opcode.0x55e`: those and the bid
////   (64). `opcode.0x6dc`: the item's guid, the minimum bid and the buyout (64 each).
//// - `0x140099c90`: one auction record is the auction id, seller, minimum bid, buyout, current
////   bid, top bidder and seconds left (64 each), the item id (18), the count (32), the budget
////   item's id (18), a 3-bit count of 32-bit multipliers, the random stats (64), the rune
////   slots (32), the rune value (64) and a last word (32).
//// - `opcode.0x563`: the total (32), the page (32), a 32-bit count of records. `opcode.0x64d`:
////   a counted list of records. `opcode.0x6dd` and `opcode.0x560`: the result (8), a record.
////   `opcode.0x565`: a record, the result (8). `opcode.0x55f`, `0x561`, `0x562`, `0x564`: one
////   record. `opcode.0x26a`: a count (32) and three prices (64 each) of the buy orders, the
////   same of the sell orders, and a 32-bit count of the player's own orders.
//// The bodies below are the widths of the client's code in its order
//// (`message_support.packed`), so their bytes owe nothing to the codec under test.

import genesis_prime/data/message/auction_filter
import genesis_prime/data/message/auction_filter_buyout_max.{
  AuctionFilterBuyoutMax,
}
import genesis_prime/data/message/auction_filter_equippable.{
  AuctionFilterEquippable,
}
import genesis_prime/data/message/auction_filter_level.{AuctionFilterLevel}
import genesis_prime/data/message/auction_filter_property_max.{
  AuctionFilterPropertyMax,
}
import genesis_prime/data/message/auction_filter_property_min.{
  AuctionFilterPropertyMin,
}
import genesis_prime/data/message/auction_filter_quality.{AuctionFilterQuality}
import genesis_prime/data/message/auction_filter_rune_slot.{
  AuctionFilterRuneSlot,
}
import genesis_prime/data/message/auction_item.{type AuctionItem, AuctionItem}
import genesis_prime/data/message/auction_post_result
import genesis_prime/data/message/credd_exchange_info.{CreddExchangeInfo}
import genesis_prime/data/message/item_auction_bid.{ItemAuctionBid}
import genesis_prime/data/message/item_auction_bid_posted.{ItemAuctionBidPosted}
import genesis_prime/data/message/item_auction_bid_result.{ItemAuctionBidResult}
import genesis_prime/data/message/item_auction_cancel.{ItemAuctionCancel}
import genesis_prime/data/message/item_auction_cancel_result.{
  ItemAuctionCancelResult,
}
import genesis_prime/data/message/item_auction_expired.{ItemAuctionExpired}
import genesis_prime/data/message/item_auction_outbid.{ItemAuctionOutbid}
import genesis_prime/data/message/item_auction_post.{ItemAuctionPost}
import genesis_prime/data/message/item_auction_post_result.{
  ItemAuctionPostResult,
}
import genesis_prime/data/message/item_auction_search.{ItemAuctionSearch}
import genesis_prime/data/message/item_auction_search_results.{
  ItemAuctionSearchResults,
}
import genesis_prime/data/message/item_auction_won.{ItemAuctionWon}
import genesis_prime/data/message/owned_item_auctions.{OwnedItemAuctions}
import gleam/list
import support/message_support
import tools/owned_test

pub fn auction_filter_request_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  // 1.0 and 2.5 as the bits of a 32-bit float.
  let one = 0x3f800000
  let two_and_a_half = 0x40200000
  let filters = [
    #(
      auction_filter.PropertyMin(AuctionFilterPropertyMin(
        property_id: 196,
        value: one,
      )),
      [#(3, 0), #(8, 196), #(32, one)],
    ),
    #(
      auction_filter.PropertyMax(AuctionFilterPropertyMax(
        property_id: 7,
        value: two_and_a_half,
      )),
      [#(3, 1), #(8, 7), #(32, two_and_a_half)],
    ),
    #(
      auction_filter.Level(AuctionFilterLevel(
        minimum: 1,
        maximum: 2_147_483_647,
      )),
      [#(3, 2), #(32, 1), #(32, 2_147_483_647)],
    ),
    #(auction_filter.Quality(AuctionFilterQuality(minimum: 2, maximum: 7)), [
      #(3, 3),
      #(4, 2),
      #(4, 7),
    ]),
    #(auction_filter.RuneSlot(AuctionFilterRuneSlot(rune_type: 17, count: 8)), [
      #(3, 4),
      #(5, 17),
      #(32, 8),
    ]),
    #(
      auction_filter.BuyoutMax(AuctionFilterBuyoutMax(price: 45_035_996_273_704)),
      [#(3, 5), #(64, 45_035_996_273_704)],
    ),
    #(
      auction_filter.Equippable(AuctionFilterEquippable(
        race_id: 16_383,
        class_id: 4,
        faction_id: 167,
        level: 50,
      )),
      [#(3, 6), #(14, 16_383), #(14, 4), #(14, 167), #(32, 50)],
    ),
  ]
  message_support.assert_codec(
    name: "0x7DC",
    body: message_support.packed(
      list.flatten([
        [#(14, 1), #(14, 2), #(14, 3), #(32, 2), #(32, 1139), #(32, 8491)],
        [#(32, list.length(filters))],
        list.flat_map(filters, fn(filter) { filter.1 }),
        [#(32, 5), #(3, 3), #(8, 42), #(32, 9)],
      ]),
    ),
    value: ItemAuctionSearch(
      family_id: 1,
      category_id: 2,
      type_id: 3,
      item_ids: [1139, 8491],
      filters: list.map(filters, fn(filter) { filter.0 }),
      flags: 5,
      sort: 3,
      sort_property: 42,
      page: 9,
    ),
    encode: item_auction_search.encode,
    decode: item_auction_search.decode,
  )
  // A filter kind of 7 is one the client's writer has no body for.
  let assert Error(_) =
    item_auction_search.decode(
      message_support.packed([
        #(14, 1),
        #(14, 0),
        #(14, 0),
        #(32, 0),
        #(32, 1),
        #(3, 7),
        #(32, 0),
        #(3, 0),
        #(8, 0),
        #(32, 0),
      ]),
    )
  message_support.assert_codec(
    name: "0x94",
    body: message_support.packed([#(18, 262_143), #(64, 77)]),
    value: ItemAuctionCancel(item_id: 262_143, auction_id: 77),
    encode: item_auction_cancel.encode,
    decode: item_auction_cancel.decode,
  )
  message_support.assert_codec(
    name: "0x55E",
    body: message_support.packed([#(18, 1139), #(64, 77), #(64, 500_000)]),
    value: ItemAuctionBid(item_id: 1139, auction_id: 77, bid: 500_000),
    encode: item_auction_bid.encode,
    decode: item_auction_bid.decode,
  )
  message_support.assert_codec(
    name: "0x6DC",
    body: message_support.packed([
      #(64, 0x0102030405060708),
      #(64, 100),
      #(64, 0),
    ]),
    value: ItemAuctionPost(
      item_guid: 0x0102030405060708,
      min_bid: 100,
      buyout: 0,
    ),
    encode: item_auction_post.encode,
    decode: item_auction_post.decode,
  )
}

/// An auction of every field's own value, with two multipliers.
fn auction() -> AuctionItem {
  AuctionItem(
    auction_id: 0x0102030405060708,
    seller_character_id: 11,
    min_bid: 12,
    buyout: 45_035_996_273_704,
    current_bid: 13,
    top_bidder_character_id: 14,
    seconds_left: 604_800,
    item_id: 262_143,
    stack_count: 4_294_967_295,
    budget_item_id: 8491,
    stat_multipliers: [0x3f800000, 0x40200000],
    random_stats: 0x1112131415161718,
    rune_slots: 0x21222324,
    rune_value: 0x3132333435363738,
    last_word: 0x41424344,
  )
}

/// The widths of the client's reader of one auction record, in its order.
fn auction_bits(auction: AuctionItem) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(64, auction.auction_id),
      #(64, auction.seller_character_id),
      #(64, auction.min_bid),
      #(64, auction.buyout),
      #(64, auction.current_bid),
      #(64, auction.top_bidder_character_id),
      #(64, auction.seconds_left),
      #(18, auction.item_id),
      #(32, auction.stack_count),
      #(18, auction.budget_item_id),
      #(3, list.length(auction.stat_multipliers)),
    ],
    list.map(auction.stat_multipliers, fn(multiplier) { #(32, multiplier) }),
    [
      #(64, auction.random_stats),
      #(32, auction.rune_slots),
      #(64, auction.rune_value),
      #(32, auction.last_word),
    ],
  ])
}

pub fn item_auction_search_results_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  let auction = auction()
  let plain = AuctionItem(..auction, auction_id: 9, stat_multipliers: [])
  message_support.assert_codec(
    name: "0x563",
    body: message_support.packed(
      list.flatten([
        [#(32, 31), #(32, 1), #(32, 2)],
        auction_bits(auction),
        auction_bits(plain),
      ]),
    ),
    value: ItemAuctionSearchResults(total: 31, page: 1, auctions: [
      auction,
      plain,
    ]),
    encode: item_auction_search_results.encode,
    decode: item_auction_search_results.decode,
  )
  message_support.assert_codec(
    name: "0x64D",
    body: message_support.packed([#(32, 1), ..auction_bits(auction)]),
    value: OwnedItemAuctions(auctions: [auction]),
    encode: owned_item_auctions.encode,
    decode: owned_item_auctions.decode,
  )
  message_support.assert_codec(
    name: "0x6DD",
    body: message_support.packed([#(8, 94), ..auction_bits(auction)]),
    value: ItemAuctionPostResult(
      result: auction_post_result.TooManyOrders,
      auction:,
    ),
    encode: item_auction_post_result.encode,
    decode: item_auction_post_result.decode,
  )
  message_support.assert_codec(
    name: "0x560",
    body: message_support.packed([#(8, 146), ..auction_bits(auction)]),
    value: ItemAuctionBidResult(
      result: auction_post_result.TooManyBids,
      auction:,
    ),
    encode: item_auction_bid_result.encode,
    decode: item_auction_bid_result.decode,
  )
  message_support.assert_codec(
    name: "0x565",
    body: message_support.packed(list.append(auction_bits(auction), [#(8, 96)])),
    value: ItemAuctionCancelResult(
      auction:,
      result: auction_post_result.NotFound,
    ),
    encode: item_auction_cancel_result.encode,
    decode: item_auction_cancel_result.decode,
  )
  let record = message_support.packed(auction_bits(auction))
  message_support.assert_codec(
    name: "0x55F",
    body: record,
    value: ItemAuctionBidPosted(auction:),
    encode: item_auction_bid_posted.encode,
    decode: item_auction_bid_posted.decode,
  )
  message_support.assert_codec(
    name: "0x561",
    body: record,
    value: ItemAuctionExpired(auction:),
    encode: item_auction_expired.encode,
    decode: item_auction_expired.decode,
  )
  message_support.assert_codec(
    name: "0x562",
    body: record,
    value: ItemAuctionOutbid(auction:),
    encode: item_auction_outbid.encode,
    decode: item_auction_outbid.decode,
  )
  message_support.assert_codec(
    name: "0x564",
    body: record,
    value: ItemAuctionWon(auction:),
    encode: item_auction_won.encode,
    decode: item_auction_won.decode,
  )
  message_support.assert_codec(
    name: "0x26A",
    body: message_support.packed([
      #(32, 1),
      #(64, 2),
      #(64, 3),
      #(64, 4),
      #(32, 5),
      #(64, 6),
      #(64, 7),
      #(64, 8),
      #(32, 0),
    ]),
    value: CreddExchangeInfo(
      buy_order_count: 1,
      buy_price_top_1: 2,
      buy_price_top_10: 3,
      buy_price_top_50: 4,
      sell_order_count: 5,
      sell_price_top_1: 6,
      sell_price_top_10: 7,
      sell_price_top_50: 8,
    ),
    encode: credd_exchange_info.encode,
    decode: credd_exchange_info.decode,
  )
}
