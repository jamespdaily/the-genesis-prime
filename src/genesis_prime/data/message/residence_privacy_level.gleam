//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of ResidencePrivacyLevel that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type ResidencePrivacyLevel {
  /// The value 0, the fact file's `opcode.0xc9`.
  Public
  /// The value 1, the fact file's `opcode.0xc9`.
  NeighborsOnly
  /// The value 2, the fact file's `opcode.0xc9`.
  RoommatesOnly
  /// The value 3, the fact file's `opcode.0xc9`.
  Private
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: ResidencePrivacyLevel) -> Int {
  case value {
    Public -> 0
    NeighborsOnly -> 1
    RoommatesOnly -> 2
    Private -> 3
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> ResidencePrivacyLevel {
  case number {
    0 -> Public
    1 -> NeighborsOnly
    2 -> RoommatesOnly
    3 -> Private
    other -> Other(other)
  }
}
