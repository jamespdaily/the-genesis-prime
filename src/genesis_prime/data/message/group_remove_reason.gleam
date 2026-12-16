//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of GroupRemoveReason that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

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

/// The number the encoder writes for a value.
pub fn to_value(value: GroupRemoveReason) -> Int {
  case value {
    Kicked -> 1
    Disconnected -> 2
    Left -> 3
    Disband -> 4
    RemovedByServer -> 5
    VoteKicked -> 6
    RemovedByServerForPvpFlag -> 9
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> GroupRemoveReason {
  case number {
    1 -> Kicked
    2 -> Disconnected
    3 -> Left
    4 -> Disband
    5 -> RemovedByServer
    6 -> VoteKicked
    9 -> RemovedByServerForPvpFlag
    other -> Other(other)
  }
}
