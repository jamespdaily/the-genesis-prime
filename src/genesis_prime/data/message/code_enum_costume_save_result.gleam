//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of CodeEnumCostumeSaveResult that `schema.toml` names, each with
//// the evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type CodeEnumCostumeSaveResult {
  /// The value 0, the fact file's `enum.CostumeSaveResult`.
  Saved
  /// The value 1, the fact file's `enum.CostumeSaveResult`.
  InvalidCostumeIndex
  /// The value 2, the fact file's `enum.CostumeSaveResult`.
  CostumeIndexNotUnlocked
  /// The value 3, the fact file's `enum.CostumeSaveResult`.
  InvalidMannequinIndex
  /// The value 4, the fact file's `enum.CostumeSaveResult`.
  UnknownMannequinError
  /// The value 5, the fact file's `enum.CostumeSaveResult`.
  ItemNotUnlocked
  /// The value 6, the fact file's `enum.CostumeSaveResult`.
  InvalidItem
  /// The value 7, the fact file's `enum.CostumeSaveResult`.
  UnusableItem
  /// The value 8, the fact file's `enum.CostumeSaveResult`.
  InvalidDye
  /// The value 9, the fact file's `enum.CostumeSaveResult`.
  DyeNotUnlocked
  /// The value 10, the fact file's `enum.CostumeSaveResult`.
  NotEnoughTokens
  /// The value 11, the fact file's `enum.CostumeSaveResult`.
  InsufficientFunds
  /// The value 12, the fact file's `enum.CostumeSaveResult`.
  UnknownError
  /// The value 13, the fact file's `enum.CostumeSaveResult`.
  Saving
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: CodeEnumCostumeSaveResult) -> Int {
  case value {
    Saved -> 0
    InvalidCostumeIndex -> 1
    CostumeIndexNotUnlocked -> 2
    InvalidMannequinIndex -> 3
    UnknownMannequinError -> 4
    ItemNotUnlocked -> 5
    InvalidItem -> 6
    UnusableItem -> 7
    InvalidDye -> 8
    DyeNotUnlocked -> 9
    NotEnoughTokens -> 10
    InsufficientFunds -> 11
    UnknownError -> 12
    Saving -> 13
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> CodeEnumCostumeSaveResult {
  case number {
    0 -> Saved
    1 -> InvalidCostumeIndex
    2 -> CostumeIndexNotUnlocked
    3 -> InvalidMannequinIndex
    4 -> UnknownMannequinError
    5 -> ItemNotUnlocked
    6 -> InvalidItem
    7 -> UnusableItem
    8 -> InvalidDye
    9 -> DyeNotUnlocked
    10 -> NotEnoughTokens
    11 -> InsufficientFunds
    12 -> UnknownError
    13 -> Saving
    other -> Other(other)
  }
}
