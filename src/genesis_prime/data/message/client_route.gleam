//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Who takes each message of the client whose entry in `schema.toml` names its
//// feature.

/// A feature that takes messages.
pub type Feature {
  Trade
}

/// A fact of the unit that a feature reads for a message.
pub type Fact {
  PictureFact
  LifeFact
  PlaceFact
  ControlFact
}

/// One message, the feature that takes it and the unit facts it reads.
pub type Route {
  Route(message_id: Int, feature: Feature, reads: List(Fact))
}

/// The messages the character takes after its unit, which arrive inside 0x038C
/// with the player in the world, in the schema's order.
pub const after_unit = [
  Route(0x018D, Trade, []),
  Route(0x0190, Trade, []),
  Route(0x0194, Trade, []),
  Route(0x0197, Trade, []),
  Route(0x018F, Trade, []),
  Route(0x018C, Trade, []),
  Route(0x0191, Trade, []),
  Route(0x0192, Trade, [PictureFact, PlaceFact, LifeFact]),
]
