//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of MatchType that `schema.toml` names, each with the evidence
//// for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type MatchType {
  /// The value 1, the fact file's `MatchMakingLib.MatchType`.
  Dungeon
  /// The value 3, the fact file's `MatchMakingLib.MatchType`.
  Arena
  /// The value 4, the fact file's `MatchMakingLib.MatchType`.
  Warplot
  /// The value 6, the fact file's `MatchMakingLib.MatchType`.
  OpenArena
  /// The value 16, the fact file's `opcode.0x5e3`.
  NoMatchType
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: MatchType) -> Int {
  case value {
    Dungeon -> 1
    Arena -> 3
    Warplot -> 4
    OpenArena -> 6
    NoMatchType -> 16
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> MatchType {
  case number {
    1 -> Dungeon
    3 -> Arena
    4 -> Warplot
    6 -> OpenArena
    16 -> NoMatchType
    other -> Other(other)
  }
}
