//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of CodeEnumCostumeUnlockResult that `schema.toml` names, each
//// with the evidence for its meaning, and `Other` for any value it does not
//// name.

/// The values of a field, as the client's code names them.
pub type CodeEnumCostumeUnlockResult {
  /// The value 0, the fact file's `enum.CostumeUnlockResult`.
  UnlockSuccess
  /// The value 1, the fact file's `enum.CostumeUnlockResult`.
  AlreadyKnown
  /// The value 2, the fact file's `enum.CostumeUnlockResult`.
  OutOfSpace
  /// The value 3, the fact file's `enum.CostumeUnlockResult`.
  UnknownFailure
  /// The value 4, the fact file's `enum.CostumeUnlockResult`.
  ForgetItemSuccess
  /// The value 5, the fact file's `enum.CostumeUnlockResult`.
  ForgetItemFailed
  /// The value 6, the fact file's `enum.CostumeUnlockResult`.
  FailedPrerequisites
  /// The value 7, the fact file's `enum.CostumeUnlockResult`.
  InsufficientCredits
  /// The value 8, the fact file's `enum.CostumeUnlockResult`.
  ItemInUse
  /// The value 9, the fact file's `enum.CostumeUnlockResult`.
  ItemNotKnown
  /// The value 10, the fact file's `enum.CostumeUnlockResult`.
  UnlockRequested
  /// The value 11, the fact file's `enum.CostumeUnlockResult`.
  ForgetRequested
  /// The value 12, the fact file's `enum.CostumeUnlockResult`.
  InvalidItem
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: CodeEnumCostumeUnlockResult) -> Int {
  case value {
    UnlockSuccess -> 0
    AlreadyKnown -> 1
    OutOfSpace -> 2
    UnknownFailure -> 3
    ForgetItemSuccess -> 4
    ForgetItemFailed -> 5
    FailedPrerequisites -> 6
    InsufficientCredits -> 7
    ItemInUse -> 8
    ItemNotKnown -> 9
    UnlockRequested -> 10
    ForgetRequested -> 11
    InvalidItem -> 12
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> CodeEnumCostumeUnlockResult {
  case number {
    0 -> UnlockSuccess
    1 -> AlreadyKnown
    2 -> OutOfSpace
    3 -> UnknownFailure
    4 -> ForgetItemSuccess
    5 -> ForgetItemFailed
    6 -> FailedPrerequisites
    7 -> InsufficientCredits
    8 -> ItemInUse
    9 -> ItemNotKnown
    10 -> UnlockRequested
    11 -> ForgetRequested
    12 -> InvalidItem
    other -> Other(other)
  }
}
