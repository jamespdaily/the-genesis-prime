//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of GroupActionResult that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type GroupActionResult {
  /// The value 1, the fact file's `lua.GroupLib.ActionResult`.
  LeaveSuccess
  /// The value 2, the fact file's `lua.GroupLib.ActionResult`.
  LeaveFailed
  /// The value 3, the fact file's `lua.GroupLib.ActionResult`.
  DisbandSuccess
  /// The value 4, the fact file's `lua.GroupLib.ActionResult`.
  DisbandFailed
  /// The value 5, the fact file's `lua.GroupLib.ActionResult`.
  KickSuccess
  /// The value 6, the fact file's `lua.GroupLib.ActionResult`.
  KickFailed
  /// The value 7, the fact file's `lua.GroupLib.ActionResult`.
  PromoteSuccess
  /// The value 8, the fact file's `lua.GroupLib.ActionResult`.
  PromoteFailed
  /// The value 9, the fact file's `lua.GroupLib.ActionResult`.
  FlagsSuccess
  /// The value 10, the fact file's `lua.GroupLib.ActionResult`.
  FlagsFailed
  /// The value 11, the fact file's `lua.GroupLib.ActionResult`.
  MemberFlagsSuccess
  /// The value 12, the fact file's `lua.GroupLib.ActionResult`.
  MemberFlagsFailed
  /// The value 13, the fact file's `lua.GroupLib.ActionResult`.
  NotInGroup
  /// The value 14, the fact file's `lua.GroupLib.ActionResult`.
  ChangeSettingsSuccess
  /// The value 15, the fact file's `lua.GroupLib.ActionResult`.
  ChangeSettingsFailed
  /// The value 16, the fact file's `lua.GroupLib.ActionResult`.
  MentoringInvalidMentor
  /// The value 17, the fact file's `lua.GroupLib.ActionResult`.
  MentoringInvalidMentee
  /// The value 18, the fact file's `lua.GroupLib.ActionResult`.
  InvalidGroup
  /// The value 19, the fact file's `lua.GroupLib.ActionResult`.
  MentoringSelf
  /// The value 20, the fact file's `lua.GroupLib.ActionResult`.
  ReadyCheckFailed
  /// The value 21, the fact file's `lua.GroupLib.ActionResult`.
  MarkingNotPermitted
  /// The value 22, the fact file's `lua.GroupLib.ActionResult`.
  InvalidMarkIndex
  /// The value 23, the fact file's `lua.GroupLib.ActionResult`.
  MentoringNotAllowed
  /// The value 24, the fact file's `lua.GroupLib.ActionResult`.
  InvalidMarkTarget
  /// The value 25, the fact file's `lua.GroupLib.ActionResult`.
  MentoringInCombat
  /// The value 27, the fact file's `lua.GroupLib.ActionResult.late`.
  AlreadyInGroupInstance
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: GroupActionResult) -> Int {
  case value {
    LeaveSuccess -> 1
    LeaveFailed -> 2
    DisbandSuccess -> 3
    DisbandFailed -> 4
    KickSuccess -> 5
    KickFailed -> 6
    PromoteSuccess -> 7
    PromoteFailed -> 8
    FlagsSuccess -> 9
    FlagsFailed -> 10
    MemberFlagsSuccess -> 11
    MemberFlagsFailed -> 12
    NotInGroup -> 13
    ChangeSettingsSuccess -> 14
    ChangeSettingsFailed -> 15
    MentoringInvalidMentor -> 16
    MentoringInvalidMentee -> 17
    InvalidGroup -> 18
    MentoringSelf -> 19
    ReadyCheckFailed -> 20
    MarkingNotPermitted -> 21
    InvalidMarkIndex -> 22
    MentoringNotAllowed -> 23
    InvalidMarkTarget -> 24
    MentoringInCombat -> 25
    AlreadyInGroupInstance -> 27
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> GroupActionResult {
  case number {
    1 -> LeaveSuccess
    2 -> LeaveFailed
    3 -> DisbandSuccess
    4 -> DisbandFailed
    5 -> KickSuccess
    6 -> KickFailed
    7 -> PromoteSuccess
    8 -> PromoteFailed
    9 -> FlagsSuccess
    10 -> FlagsFailed
    11 -> MemberFlagsSuccess
    12 -> MemberFlagsFailed
    13 -> NotInGroup
    14 -> ChangeSettingsSuccess
    15 -> ChangeSettingsFailed
    16 -> MentoringInvalidMentor
    17 -> MentoringInvalidMentee
    18 -> InvalidGroup
    19 -> MentoringSelf
    20 -> ReadyCheckFailed
    21 -> MarkingNotPermitted
    22 -> InvalidMarkIndex
    23 -> MentoringNotAllowed
    24 -> InvalidMarkTarget
    25 -> MentoringInCombat
    27 -> AlreadyInGroupInstance
    other -> Other(other)
  }
}
