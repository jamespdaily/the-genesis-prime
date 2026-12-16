//// A stub: the type of `group_action_result`, with a codec that fails every test of it until
//// the generated file takes its place.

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
  /// A value the schema does not name.
  Other(Int)
}

pub fn to_value(value: GroupActionResult) -> Int {
  let _ = value
  0
}

pub fn from_value(number: Int) -> GroupActionResult {
  let _ = number
  Other(0)
}
