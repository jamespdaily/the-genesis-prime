//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of MatchQueueResult that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type MatchQueueResult {
  /// The value 1, the fact file's `MatchMakingLib.MatchQueueResult`.
  InGame
  /// The value 2, the fact file's `MatchMakingLib.MatchQueueResult`.
  Level
  /// The value 4, the fact file's `MatchMakingLib.MatchQueueResult`.
  TypeMismatch
  /// The value 5, the fact file's `MatchMakingLib.MatchQueueResult`.
  OfflineGroupMember
  /// The value 6, the fact file's `MatchMakingLib.MatchQueueResult`.
  Role
  /// The value 7, the fact file's `MatchMakingLib.MatchQueueResult`.
  NotInGroup
  /// The value 8, the fact file's `MatchMakingLib.MatchQueueResult`.
  GroupMemberMatching
  /// The value 9, the fact file's `MatchMakingLib.MatchQueueResult`.
  InvalidGame
  /// The value 11, the fact file's `MatchMakingLib.MatchQueueResult`.
  Left
  /// The value 12, the fact file's `MatchMakingLib.MatchQueueResult`.
  Declined
  /// The value 14, the fact file's `MatchMakingLib.MatchQueueResult`.
  UnableToQueue
  /// The value 15, the fact file's `MatchMakingLib.MatchQueueResult`.
  RemovedByServer
  /// The value 21, the fact file's `MatchMakingLib.MatchQueueResult`.
  NotQueued
  /// The value 23, the fact file's `MatchMakingLib.MatchQueueResult`.
  NotWaitingToAccept
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: MatchQueueResult) -> Int {
  case value {
    InGame -> 1
    Level -> 2
    TypeMismatch -> 4
    OfflineGroupMember -> 5
    Role -> 6
    NotInGroup -> 7
    GroupMemberMatching -> 8
    InvalidGame -> 9
    Left -> 11
    Declined -> 12
    UnableToQueue -> 14
    RemovedByServer -> 15
    NotQueued -> 21
    NotWaitingToAccept -> 23
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> MatchQueueResult {
  case number {
    1 -> InGame
    2 -> Level
    4 -> TypeMismatch
    5 -> OfflineGroupMember
    6 -> Role
    7 -> NotInGroup
    8 -> GroupMemberMatching
    9 -> InvalidGame
    11 -> Left
    12 -> Declined
    14 -> UnableToQueue
    15 -> RemovedByServer
    21 -> NotQueued
    23 -> NotWaitingToAccept
    other -> Other(other)
  }
}
