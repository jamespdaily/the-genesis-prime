//// A stub: the type of `group_remove_reason`, with a codec that fails every test of it until
//// the generated file takes its place.

/// The values of a field, as the client's code names them.
pub type GroupRemoveReason {
  /// The value 1, the fact file's `lua.GroupLib.RemoveReason`.
  Kicked
  /// The value 2, the fact file's `lua.GroupLib.RemoveReason`.
  Disconnected
  /// The value 3, the fact file's `lua.GroupLib.RemoveReason`.
  Left
  /// The value 4, the fact file's `lua.GroupLib.RemoveReason`.
  Disband
  /// The value 5, the fact file's `lua.GroupLib.RemoveReason`.
  RemovedByServer
  /// The value 6, the fact file's `lua.GroupLib.RemoveReason`.
  VoteKicked
  /// The value 9, the fact file's `lua.GroupLib.RemoveReason`.
  RemovedByServerForPvpFlag
  /// A value the schema does not name.
  Other(Int)
}

pub fn to_value(value: GroupRemoveReason) -> Int {
  let _ = value
  0
}

pub fn from_value(number: Int) -> GroupRemoveReason {
  let _ = number
  Other(0)
}
