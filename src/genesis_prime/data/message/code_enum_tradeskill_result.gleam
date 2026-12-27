//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of CodeEnumTradeskillResult that `schema.toml` names, each with
//// the evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type CodeEnumTradeskillResult {
  /// The value 0, the fact file's `CodeEnumTradeskillResult`.
  Success
  /// The value 1, the fact file's `CodeEnumTradeskillResult`.
  InsufficentFund
  /// The value 2, the fact file's `CodeEnumTradeskillResult`.
  InvalidItem
  /// The value 3, the fact file's `CodeEnumTradeskillResult`.
  InvalidSlot
  /// The value 4, the fact file's `CodeEnumTradeskillResult`.
  MissingEngravingStation
  /// The value 5, the fact file's `CodeEnumTradeskillResult`.
  Unlocked
  /// The value 6, the fact file's `CodeEnumTradeskillResult`.
  UnknownError
  /// The value 7, the fact file's `CodeEnumTradeskillResult`.
  RuneExists
  /// The value 8, the fact file's `CodeEnumTradeskillResult`.
  MissingRune
  /// The value 9, the fact file's `CodeEnumTradeskillResult`.
  DuplicateRune
  /// The value 10, the fact file's `CodeEnumTradeskillResult`.
  AttemptFailed
  /// The value 11, the fact file's `CodeEnumTradeskillResult`.
  RuneSlotLimit
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: CodeEnumTradeskillResult) -> Int {
  case value {
    Success -> 0
    InsufficentFund -> 1
    InvalidItem -> 2
    InvalidSlot -> 3
    MissingEngravingStation -> 4
    Unlocked -> 5
    UnknownError -> 6
    RuneExists -> 7
    MissingRune -> 8
    DuplicateRune -> 9
    AttemptFailed -> 10
    RuneSlotLimit -> 11
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> CodeEnumTradeskillResult {
  case number {
    0 -> Success
    1 -> InsufficentFund
    2 -> InvalidItem
    3 -> InvalidSlot
    4 -> MissingEngravingStation
    5 -> Unlocked
    6 -> UnknownError
    7 -> RuneExists
    8 -> MissingRune
    9 -> DuplicateRune
    10 -> AttemptFailed
    11 -> RuneSlotLimit
    other -> Other(other)
  }
}
