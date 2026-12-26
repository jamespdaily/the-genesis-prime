//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of PublicEventUnitMarkKind that `schema.toml` names, each with
//// the evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type PublicEventUnitMarkKind {
  /// The value 0, the fact file's `0x14047e7e0`.
  PublicEventMark
  /// The value 2, the fact file's `0x14047e920`.
  PublicEventObjectiveMark
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: PublicEventUnitMarkKind) -> Int {
  case value {
    PublicEventMark -> 0
    PublicEventObjectiveMark -> 2
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> PublicEventUnitMarkKind {
  case number {
    0 -> PublicEventMark
    2 -> PublicEventObjectiveMark
    other -> Other(other)
  }
}
