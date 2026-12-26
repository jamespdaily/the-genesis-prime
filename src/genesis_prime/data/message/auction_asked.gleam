//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `auction`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/credd_exchange_request.{
  type CreddExchangeRequest,
}
import genesis_prime/data/message/item_auction_bid.{type ItemAuctionBid}
import genesis_prime/data/message/item_auction_cancel.{type ItemAuctionCancel}
import genesis_prime/data/message/item_auction_post.{type ItemAuctionPost}
import genesis_prime/data/message/item_auction_search.{type ItemAuctionSearch}
import genesis_prime/data/message/own_auctions_request.{type OwnAuctionsRequest}

/// A message the feature takes, with what it says.
pub type AuctionAsked {
  /// 0x03ED: the client asks for the player's own auction list, with an empty
  /// body.
  OwnAuctionsRequest(message: OwnAuctionsRequest)
  /// 0x0269: the client asks for the CREDD exchange price, with an empty body.
  CreddExchangeRequest(message: CreddExchangeRequest)
  /// 0x0094: the client cancels one of the player's item auctions.
  ItemAuctionCancel(message: ItemAuctionCancel)
  /// 0x055E: the client bids on an item auction; a bid equal to the buyout buys
  /// it.
  ItemAuctionBid(message: ItemAuctionBid)
  /// 0x06DC: the client posts an item for auction.
  ItemAuctionPost(message: ItemAuctionPost)
  /// 0x07DC: the client searches the item auctions: by one of a family, a
  /// category, a type or a list of items, with filters, flags (bit 1 reverses),
  /// a sort, the sort's property and a page.
  ItemAuctionSearch(message: ItemAuctionSearch)
}
