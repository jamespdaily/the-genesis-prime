//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of NeighbourLevel that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type NeighbourLevel {
  /// The value 0, the fact file's `HousingLib.NeighborPermissionLevel`.
  Normal
  /// The value 1, the fact file's `HousingLib.NeighborPermissionLevel`.
  Roommate
  /// The value 2, the fact file's `HousingLib.NeighborPermissionLevel`.
  Account
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: NeighbourLevel) -> Int {
  case value {
    Normal -> 0
    Roommate -> 1
    Account -> 2
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> NeighbourLevel {
  case number {
    0 -> Normal
    1 -> Roommate
    2 -> Account
    other -> Other(other)
  }
}
