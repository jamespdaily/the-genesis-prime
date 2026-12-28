//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Who takes each message of the client whose entry in `schema.toml` names its
//// feature.

/// A feature that takes messages.
pub type Feature {
  Auction
  Market
  Trade
  Repair
  Conversion
  FriendWindow
  HousingPlug
  HousingDecor
  HousingVisit
  Instance
  Finder
  ItemStore
  RuneSlots
  GuildBank
}

/// A fact about the unit that a rule of the character reads.
pub type Fact {
  /// The units the player has in view.
  PictureFact
  /// Whether the player is alive, and how.
  LifeFact
  /// Where the player is.
  PlaceFact
  /// What controls the player's own unit: whether the client moves it, and the
  /// crowd control states it is held in.
  ControlFact
}

/// One message, the feature that takes it and the unit facts it reads.
pub type Route {
  Route(message_id: Int, feature: Feature, reads: List(Fact))
}

/// The messages the character takes after its unit, which arrive inside 0x038C
/// with the player in the world, in the schema's order.
pub const after_unit = [
  Route(0x03ED, Auction, []),
  Route(0x03EC, Market, []),
  Route(0x0269, Auction, []),
  Route(0x0093, Market, []),
  Route(0x03E6, Market, []),
  Route(0x06DA, Market, [PictureFact, PlaceFact]),
  Route(0x0094, Auction, []),
  Route(0x055E, Auction, [PictureFact, PlaceFact]),
  Route(0x06DC, Auction, [PictureFact, PlaceFact]),
  Route(0x07DC, Auction, []),
  Route(0x018D, Trade, []),
  Route(0x0190, Trade, []),
  Route(0x0194, Trade, []),
  Route(0x0197, Trade, []),
  Route(0x018F, Trade, []),
  Route(0x018C, Trade, []),
  Route(0x0191, Trade, []),
  Route(0x0192, Trade, [PictureFact, PlaceFact, LifeFact]),
  Route(0x014C, Repair, [PictureFact, LifeFact, PlaceFact]),
  Route(0x00D7, Conversion, [PictureFact, PlaceFact]),
  Route(0x03BF, FriendWindow, []),
  Route(0x03C8, FriendWindow, []),
  Route(0x00B8, FriendWindow, []),
  Route(0x039B, FriendWindow, []),
  Route(0x039E, FriendWindow, []),
  Route(0x03A7, FriendWindow, []),
  Route(0x03AC, FriendWindow, []),
  Route(0x03B7, FriendWindow, []),
  Route(0x0525, HousingPlug, []),
  Route(0x052F, HousingPlug, [LifeFact, PlaceFact]),
  Route(0x0510, HousingPlug, [PlaceFact]),
  Route(0x050B, HousingDecor, [PictureFact, LifeFact, PlaceFact]),
  Route(0x04E7, HousingDecor, [PictureFact, LifeFact, PlaceFact]),
  Route(0x053C, HousingDecor, [PictureFact, LifeFact, PlaceFact]),
  Route(0x04EC, HousingDecor, [PictureFact, LifeFact, PlaceFact]),
  Route(0x04E6, HousingDecor, []),
  Route(0x0531, HousingVisit, [LifeFact, PlaceFact]),
  Route(0x0397, FriendWindow, []),
  Route(0x0398, FriendWindow, []),
  Route(0x03A1, FriendWindow, []),
  Route(0x03A2, FriendWindow, []),
  Route(0x03AF, FriendWindow, []),
  Route(0x039D, FriendWindow, []),
  Route(0x0512, FriendWindow, []),
  Route(0x0513, FriendWindow, []),
  Route(0x0515, FriendWindow, []),
  Route(0x0518, FriendWindow, []),
  Route(0x00C9, HousingVisit, []),
  Route(0x052D, HousingVisit, []),
  Route(0x052E, HousingVisit, [LifeFact, PlaceFact]),
  Route(0x0411, Instance, [LifeFact]),
  Route(0x057C, Instance, [LifeFact]),
  Route(0x0719, Instance, [LifeFact]),
  Route(0x07B4, Instance, [LifeFact]),
  Route(0x05EF, Finder, [LifeFact]),
  Route(0x05F3, Finder, [LifeFact]),
  Route(0x05F8, Finder, [LifeFact]),
  Route(0x05F9, Finder, [LifeFact]),
  Route(0x05B6, Finder, [LifeFact]),
  Route(0x05B2, Finder, [LifeFact]),
  Route(0x05B4, Finder, [LifeFact]),
  Route(0x05B5, Finder, [LifeFact]),
  Route(0x05C8, Finder, [LifeFact]),
  Route(0x05DA, Finder, [LifeFact]),
  Route(0x0606, Finder, [LifeFact]),
  Route(0x082D, ItemStore, []),
  Route(0x082A, ItemStore, []),
  Route(0x0828, ItemStore, []),
  Route(0x082E, ItemStore, []),
  Route(0x085B, RuneSlots, [PictureFact, LifeFact, PlaceFact]),
  Route(0x0859, RuneSlots, [PictureFact, LifeFact, PlaceFact]),
  Route(0x085A, RuneSlots, [PictureFact, LifeFact, PlaceFact]),
  Route(0x085C, RuneSlots, [PictureFact, LifeFact, PlaceFact]),
  Route(0x04A8, GuildBank, [PictureFact, PlaceFact]),
  Route(0x0477, GuildBank, [PictureFact, PlaceFact]),
  Route(0x0471, GuildBank, [PictureFact, PlaceFact]),
  Route(0x0473, GuildBank, [PictureFact, PlaceFact]),
]
