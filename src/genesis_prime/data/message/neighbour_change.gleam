//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of NeighbourChange that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type NeighbourChange {
  /// The value 0, the fact file's `opcode.0x519`.
  Added
  /// The value 1, the fact file's `opcode.0x519`.
  LevelSet
  /// The value 2, the fact file's `opcode.0x519`.
  Removed
  /// The value 3, the fact file's `opcode.0x519.refresh`.
  AskAgain
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: NeighbourChange) -> Int {
  case value {
    Added -> 0
    LevelSet -> 1
    Removed -> 2
    AskAgain -> 3
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> NeighbourChange {
  case number {
    0 -> Added
    1 -> LevelSet
    2 -> Removed
    3 -> AskAgain
    other -> Other(other)
  }
}
