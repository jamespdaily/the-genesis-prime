//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of DuelEndReason that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type DuelEndReason {
  /// The value 0, the fact file's `opcode.0x894`.
  Defeated
  /// The value 1, the fact file's `opcode.0x894`.
  LeftArea
  /// The value 2, the fact file's `opcode.0x894`.
  Forfeit
  /// The value 3, the fact file's `opcode.0x894`.
  ForfeitByLeaving
  /// The value 4, the fact file's `opcode.0x894`.
  Declined
  /// The value 5, the fact file's `opcode.0x894`.
  Cancelled
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: DuelEndReason) -> Int {
  case value {
    Defeated -> 0
    LeftArea -> 1
    Forfeit -> 2
    ForfeitByLeaving -> 3
    Declined -> 4
    Cancelled -> 5
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> DuelEndReason {
  case number {
    0 -> Defeated
    1 -> LeftArea
    2 -> Forfeit
    3 -> ForfeitByLeaving
    4 -> Declined
    5 -> Cancelled
    other -> Other(other)
  }
}
