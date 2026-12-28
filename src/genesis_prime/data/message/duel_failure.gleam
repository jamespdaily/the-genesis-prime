//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of DuelFailure that `schema.toml` names, each with the evidence
//// for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type DuelFailure {
  /// The value 1, the fact file's `enum.DuelFailure`.
  RequestPending
  /// The value 2, the fact file's `enum.DuelFailure`.
  TargetRequestPending
  /// The value 3, the fact file's `enum.DuelFailure`.
  InCombat
  /// The value 4, the fact file's `enum.DuelFailure`.
  TargetInCombat
  /// The value 5, the fact file's `enum.DuelFailure`.
  AlreadyDueling
  /// The value 6, the fact file's `enum.DuelFailure`.
  TargetAlreadyDueling
  /// The value 7, the fact file's `enum.DuelFailure`.
  CannotDuelNow
  /// The value 8, the fact file's `enum.DuelFailure`.
  TooFar
  /// The value 9, the fact file's `enum.DuelFailure`.
  OtherFaction
  /// The value 10, the fact file's `enum.DuelFailure`.
  OtherPhase
  /// The value 11, the fact file's `enum.DuelFailure`.
  IgnoredByTarget
  /// The value 12, the fact file's `enum.DuelFailure`.
  InvalidTarget
  /// The value 13, the fact file's `enum.DuelFailure`.
  NotAllowedHere
  /// The value 14, the fact file's `enum.DuelFailure`.
  NotAllowedWhereTargetIs
  /// The value 15, the fact file's `enum.DuelFailure`.
  TargetTakesNoRequests
  /// The value 16, the fact file's `enum.DuelFailure`.
  Dead
  /// The value 17, the fact file's `enum.DuelFailure`.
  TargetDead
  /// The value 18, the fact file's `enum.DuelFailure`.
  CrossFactionGroup
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: DuelFailure) -> Int {
  case value {
    RequestPending -> 1
    TargetRequestPending -> 2
    InCombat -> 3
    TargetInCombat -> 4
    AlreadyDueling -> 5
    TargetAlreadyDueling -> 6
    CannotDuelNow -> 7
    TooFar -> 8
    OtherFaction -> 9
    OtherPhase -> 10
    IgnoredByTarget -> 11
    InvalidTarget -> 12
    NotAllowedHere -> 13
    NotAllowedWhereTargetIs -> 14
    TargetTakesNoRequests -> 15
    Dead -> 16
    TargetDead -> 17
    CrossFactionGroup -> 18
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> DuelFailure {
  case number {
    1 -> RequestPending
    2 -> TargetRequestPending
    3 -> InCombat
    4 -> TargetInCombat
    5 -> AlreadyDueling
    6 -> TargetAlreadyDueling
    7 -> CannotDuelNow
    8 -> TooFar
    9 -> OtherFaction
    10 -> OtherPhase
    11 -> IgnoredByTarget
    12 -> InvalidTarget
    13 -> NotAllowedHere
    14 -> NotAllowedWhereTargetIs
    15 -> TargetTakesNoRequests
    16 -> Dead
    17 -> TargetDead
    18 -> CrossFactionGroup
    other -> Other(other)
  }
}
