//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of AuctionEventType that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type AuctionEventType {
  /// The value 0, the fact file's `MarketplaceLib.AuctionEventType`.
  Posted
  /// The value 1, the fact file's `MarketplaceLib.AuctionEventType`.
  Bid
  /// The value 2, the fact file's `MarketplaceLib.AuctionEventType`.
  Filled
  /// The value 3, the fact file's `MarketplaceLib.AuctionEventType`.
  Expired
  /// The value 4, the fact file's `MarketplaceLib.AuctionEventType`.
  Cancelled
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: AuctionEventType) -> Int {
  case value {
    Posted -> 0
    Bid -> 1
    Filled -> 2
    Expired -> 3
    Cancelled -> 4
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> AuctionEventType {
  case number {
    0 -> Posted
    1 -> Bid
    2 -> Filled
    3 -> Expired
    4 -> Cancelled
    other -> Other(other)
  }
}
