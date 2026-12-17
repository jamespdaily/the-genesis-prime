//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of GroupResult that `schema.toml` names, each with the evidence
//// for its meaning, and `Other` for any value it does not name.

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

/// The number the encoder writes for a value.
pub fn to_value(value: GroupResult) -> Int {
  case value {
    Sent -> 0
    Declined -> 1
    Accepted -> 2
    NoPermissions -> 3
    PlayerNotFound -> 5
    Grouped -> 6
    Pending -> 7
    ExpiredInviter -> 8
    IsInvited -> 9
    ExpiredInvitee -> 10
    InvitedYou -> 11
    RealmNotFound -> 12
    Full -> 13
    RoleFull -> 14
    NoInvitingSelf -> 15
    ServerControlled -> 16
    GroupNotFound -> 17
    NotAcceptingRequests -> 18
    Busy -> 19
    SentToLeader -> 20
    LeaderOffline -> 21
    WrongFaction -> 22
    PrivilegeRestricted -> 23
    PvpFlagRestriction -> 24
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> GroupResult {
  case number {
    0 -> Sent
    1 -> Declined
    2 -> Accepted
    3 -> NoPermissions
    5 -> PlayerNotFound
    6 -> Grouped
    7 -> Pending
    8 -> ExpiredInviter
    9 -> IsInvited
    10 -> ExpiredInvitee
    11 -> InvitedYou
    12 -> RealmNotFound
    13 -> Full
    14 -> RoleFull
    15 -> NoInvitingSelf
    16 -> ServerControlled
    17 -> GroupNotFound
    18 -> NotAcceptingRequests
    19 -> Busy
    20 -> SentToLeader
    21 -> LeaderOffline
    22 -> WrongFaction
    23 -> PrivilegeRestricted
    24 -> PvpFlagRestriction
    other -> Other(other)
  }
}
