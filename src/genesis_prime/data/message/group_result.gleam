//// A stub: the type of `group_result`, with a codec that fails every test of it until
//// the generated file takes its place.

/// The values of a field, as the client's code names them.
pub type GroupResult {
  /// The value 0, the fact file's `lua.GroupLib.Result`.
  Sent
  /// The value 1, the fact file's `lua.GroupLib.Result`.
  Declined
  /// The value 2, the fact file's `lua.GroupLib.Result`.
  Accepted
  /// The value 3, the fact file's `lua.GroupLib.Result`.
  NoPermissions
  /// The value 5, the fact file's `lua.GroupLib.Result`.
  PlayerNotFound
  /// The value 6, the fact file's `lua.GroupLib.Result`.
  Grouped
  /// The value 7, the fact file's `lua.GroupLib.Result`.
  Pending
  /// The value 8, the fact file's `lua.GroupLib.Result`.
  ExpiredInviter
  /// The value 9, the fact file's `lua.GroupLib.Result`.
  IsInvited
  /// The value 10, the fact file's `lua.GroupLib.Result`.
  ExpiredInvitee
  /// The value 11, the fact file's `lua.GroupLib.Result`.
  InvitedYou
  /// The value 12, the fact file's `lua.GroupLib.Result`.
  RealmNotFound
  /// The value 13, the fact file's `lua.GroupLib.Result`.
  Full
  /// The value 14, the fact file's `lua.GroupLib.Result`.
  RoleFull
  /// The value 15, the fact file's `lua.GroupLib.Result`.
  NoInvitingSelf
  /// The value 16, the fact file's `lua.GroupLib.Result`.
  ServerControlled
  /// The value 17, the fact file's `lua.GroupLib.Result`.
  GroupNotFound
  /// The value 18, the fact file's `lua.GroupLib.Result`.
  NotAcceptingRequests
  /// The value 19, the fact file's `lua.GroupLib.Result`.
  Busy
  /// The value 20, the fact file's `lua.GroupLib.Result`.
  SentToLeader
  /// The value 21, the fact file's `lua.GroupLib.Result`.
  LeaderOffline
  /// The value 22, the fact file's `lua.GroupLib.Result`.
  WrongFaction
  /// The value 23, the fact file's `lua.GroupLib.Result`.
  PrivilegeRestricted
  /// The value 24, the fact file's `lua.GroupLib.Result`.
  PvpFlagRestriction
  /// A value the schema does not name.
  Other(Int)
}

pub fn to_value(value: GroupResult) -> Int {
  let _ = value
  0
}

pub fn from_value(number: Int) -> GroupResult {
  let _ = number
  Other(0)
}
