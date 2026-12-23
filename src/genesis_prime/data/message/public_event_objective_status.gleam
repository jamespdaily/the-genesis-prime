//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of PublicEventObjectiveStatus that `schema.toml` names, each
//// with the evidence for its meaning, and `Other` for any value it does not
//// name.

/// The values of a field, as the client's code names them.
pub type PublicEventObjectiveStatus {
  /// The value 0, the fact file's `0x14007b2d0`.
  Inactive
  /// The value 1, the fact file's `0x14007b2d0`.
  Active
  /// The value 2, the fact file's `0x14007b2d0`.
  Succeeded
  /// The value 3, the fact file's `0x14007b2d0`.
  Failed
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: PublicEventObjectiveStatus) -> Int {
  case value {
    Inactive -> 0
    Active -> 1
    Succeeded -> 2
    Failed -> 3
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> PublicEventObjectiveStatus {
  case number {
    0 -> Inactive
    1 -> Active
    2 -> Succeeded
    3 -> Failed
    other -> Other(other)
  }
}
