//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of RecallAction that `schema.toml` names, each with the evidence
//// for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type RecallAction {
  /// The value 1, the fact file's `opcode.0x831`.
  RecallBind
  /// The value 2, the fact file's `opcode.0x831`.
  RecallHouse
  /// The value 3, the fact file's `opcode.0x831`.
  RecallDeath
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: RecallAction) -> Int {
  case value {
    RecallBind -> 1
    RecallHouse -> 2
    RecallDeath -> 3
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> RecallAction {
  case number {
    1 -> RecallBind
    2 -> RecallHouse
    3 -> RecallDeath
    other -> Other(other)
  }
}
