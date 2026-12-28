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
  /// The value 10, the fact file's `MatchMakingLib.MatchQueueResult`.
  InvalidTeamMember
  /// The value 11, the fact file's `MatchMakingLib.MatchQueueResult`.
  Left
  /// The value 12, the fact file's `MatchMakingLib.MatchQueueResult`.
  Declined
  /// The value 14, the fact file's `MatchMakingLib.MatchQueueResult`.
  UnableToQueue
  /// The value 15, the fact file's `MatchMakingLib.MatchQueueResult`.
  RemovedByServer
  /// The value 18, the fact file's `MatchMakingLib.MatchQueueResult`.
  CannotKickYourself
  /// The value 19, the fact file's `MatchMakingLib.MatchQueueResult`.
  KickAlreadyActive
  /// The value 20, the fact file's `MatchMakingLib.MatchQueueResult`.
  PersonalKickCooldown
  /// The value 21, the fact file's `MatchMakingLib.MatchQueueResult`.
  NotQueued
  /// The value 23, the fact file's `MatchMakingLib.MatchQueueResult`.
  NotWaitingToAccept
  /// The value 24, the fact file's `MatchMakingLib.MatchQueueResult`.
  GlobalKickCooldown
  /// The value 29, the fact file's `MatchMakingLib.MatchQueueResult`.
  SurrenderAlreadyActive
  /// The value 30, the fact file's `MatchMakingLib.MatchQueueResult`.
  PersonalSurrenderCooldown
  /// The value 33, the fact file's `MatchMakingLib.MatchQueueResult`.
  SurrenderPermissionDenied
  /// The value 40, the fact file's `MatchMakingLib.MatchQueueResult`.
  VoteKickMustBeOnWorld
  /// The value 42, the fact file's `MatchMakingLib.MatchQueueResult`.
  SurrenderMustBeOnWorld
  /// The value 46, the fact file's `MatchMakingLib.MatchQueueResult`.
  VoteKickDisabled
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
    InvalidTeamMember -> 10
    Left -> 11
    Declined -> 12
    UnableToQueue -> 14
    RemovedByServer -> 15
    CannotKickYourself -> 18
    KickAlreadyActive -> 19
    PersonalKickCooldown -> 20
    NotQueued -> 21
    NotWaitingToAccept -> 23
    GlobalKickCooldown -> 24
    SurrenderAlreadyActive -> 29
    PersonalSurrenderCooldown -> 30
    SurrenderPermissionDenied -> 33
    VoteKickMustBeOnWorld -> 40
    SurrenderMustBeOnWorld -> 42
    VoteKickDisabled -> 46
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
    10 -> InvalidTeamMember
    11 -> Left
    12 -> Declined
    14 -> UnableToQueue
    15 -> RemovedByServer
    18 -> CannotKickYourself
    19 -> KickAlreadyActive
    20 -> PersonalKickCooldown
    21 -> NotQueued
    23 -> NotWaitingToAccept
    24 -> GlobalKickCooldown
    29 -> SurrenderAlreadyActive
    30 -> PersonalSurrenderCooldown
    33 -> SurrenderPermissionDenied
    40 -> VoteKickMustBeOnWorld
    42 -> SurrenderMustBeOnWorld
    46 -> VoteKickDisabled
    other -> Other(other)
  }
}
