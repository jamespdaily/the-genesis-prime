//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of AuctionPostResult that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type AuctionPostResult {
  /// The value 0, the fact file's `MarketplaceLib.AuctionPostResult`.
  PostOk
  /// The value 5, the fact file's `MarketplaceLib.AuctionPostResult`.
  DbFailure
  /// The value 6, the fact file's `MarketplaceLib.AuctionPostResult`.
  ItemBadId
  /// The value 19, the fact file's `MarketplaceLib.AuctionPostResult`.
  NotEnoughToFillQuantity
  /// The value 20, the fact file's `MarketplaceLib.AuctionPostResult`.
  NotEnoughCash
  /// The value 89, the fact file's `MarketplaceLib.AuctionPostResult`.
  NotReady
  /// The value 90, the fact file's `MarketplaceLib.AuctionPostResult`.
  CannotFillOrder
  /// The value 94, the fact file's `MarketplaceLib.AuctionPostResult`.
  TooManyOrders
  /// The value 95, the fact file's `MarketplaceLib.AuctionPostResult`.
  OrderTooBig
  /// The value 96, the fact file's `MarketplaceLib.AuctionPostResult`.
  NotFound
  /// The value 97, the fact file's `MarketplaceLib.AuctionPostResult`.
  BidTooLow
  /// The value 98, the fact file's `MarketplaceLib.AuctionPostResult`.
  OwnItem
  /// The value 99, the fact file's `MarketplaceLib.AuctionPostResult`.
  BidTooHigh
  /// The value 100, the fact file's `MarketplaceLib.AuctionPostResult`.
  AlreadyHasBid
  /// The value 146, the fact file's `MarketplaceLib.AuctionPostResult`.
  TooManyBids
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: AuctionPostResult) -> Int {
  case value {
    PostOk -> 0
    DbFailure -> 5
    ItemBadId -> 6
    NotEnoughToFillQuantity -> 19
    NotEnoughCash -> 20
    NotReady -> 89
    CannotFillOrder -> 90
    TooManyOrders -> 94
    OrderTooBig -> 95
    NotFound -> 96
    BidTooLow -> 97
    OwnItem -> 98
    BidTooHigh -> 99
    AlreadyHasBid -> 100
    TooManyBids -> 146
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> AuctionPostResult {
  case number {
    0 -> PostOk
    5 -> DbFailure
    6 -> ItemBadId
    19 -> NotEnoughToFillQuantity
    20 -> NotEnoughCash
    89 -> NotReady
    90 -> CannotFillOrder
    94 -> TooManyOrders
    95 -> OrderTooBig
    96 -> NotFound
    97 -> BidTooLow
    98 -> OwnItem
    99 -> BidTooHigh
    100 -> AlreadyHasBid
    146 -> TooManyBids
    other -> Other(other)
  }
}
