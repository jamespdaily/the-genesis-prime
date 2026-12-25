//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of PublicEventLeaveReason that `schema.toml` names, each with
//// the evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type PublicEventLeaveReason {
  /// The value 0, the fact file's `0x140687d40`.
  Logout
  /// The value 1, the fact file's `0x140687d40`.
  CompleteSuccess
  /// The value 2, the fact file's `0x140687d40`.
  CompleteFailure
  /// The value 3, the fact file's `0x140687d40`.
  LeftArea
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: PublicEventLeaveReason) -> Int {
  case value {
    Logout -> 0
    CompleteSuccess -> 1
    CompleteFailure -> 2
    LeftArea -> 3
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> PublicEventLeaveReason {
  case number {
    0 -> Logout
    1 -> CompleteSuccess
    2 -> CompleteFailure
    3 -> LeftArea
    other -> Other(other)
  }
}
