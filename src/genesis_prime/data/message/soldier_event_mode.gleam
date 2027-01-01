//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of SoldierEventMode that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type SoldierEventMode {
  /// The value 0, the fact file's `PathMission.SoldierEvent.enums`.
  Inactive
  /// The value 1, the fact file's `PathMission.SoldierEvent.enums`.
  Setup
  /// The value 2, the fact file's `PathMission.SoldierEvent.enums`.
  InitialDelay
  /// The value 3, the fact file's `PathMission.SoldierEvent.enums`.
  Active
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: SoldierEventMode) -> Int {
  case value {
    Inactive -> 0
    Setup -> 1
    InitialDelay -> 2
    Active -> 3
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> SoldierEventMode {
  case number {
    0 -> Inactive
    1 -> Setup
    2 -> InitialDelay
    3 -> Active
    other -> Other(other)
  }
}
