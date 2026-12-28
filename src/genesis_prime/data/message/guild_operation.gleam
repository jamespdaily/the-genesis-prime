//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of GuildOperation that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type GuildOperation {
  /// The value 1, the fact file's `opcode.0x4b1`.
  Disband
  /// The value 2, the fact file's `opcode.0x4b1`.
  AddRank
  /// The value 3, the fact file's `opcode.0x4b1`.
  RemoveRank
  /// The value 4, the fact file's `opcode.0x4b1`.
  ModifyRank
  /// The value 5, the fact file's `opcode.0x4b1`.
  NominateOrVote
  /// The value 6, the fact file's `opcode.0x4b1`.
  Promote
  /// The value 7, the fact file's `opcode.0x4b1`.
  Demote
  /// The value 8, the fact file's `opcode.0x4b1`.
  Invite
  /// The value 9, the fact file's `opcode.0x4b1`.
  Kick
  /// The value 10, the fact file's `opcode.0x4b1`.
  Leave
  /// The value 11, the fact file's `opcode.0x4b1`.
  RequestRoster
  /// The value 15, the fact file's `opcode.0x4b1`.
  RenameRank
  /// The value 16, the fact file's `opcode.0x4b1`.
  SetNameplate
  /// The value 21, the fact file's `opcode.0x4b1`.
  MakeLeader
  /// The value 22, the fact file's `0x14057f920`.
  RenameBankTab
  /// The value 23, the fact file's `0x14057f9a0`.
  SetBankTabRights
  /// The value 24, the fact file's `0x14057fa20`.
  SetBankMoneyLimit
  /// The value 25, the fact file's `0x14057fb80`.
  UnlockPerk
  /// The value 26, the fact file's `opcode.0x4b2`.
  ActivatePerk
  /// The value 27, the fact file's `opcode.0x4b1`.
  SetMessageOfTheDay
  /// The value 28, the fact file's `opcode.0x4b1`.
  SetNote
  /// The value 29, the fact file's `opcode.0x4b1`.
  SetFlags
  /// The value 30, the fact file's `0x14057faa0`.
  SetBankRepairLimit
  /// The value 31, the fact file's `0x14057f020`.
  RequestBankLog
  /// The value 32, the fact file's `0x14069ba10`.
  RequestEventLog
  /// The value 33, the fact file's `opcode.0x4b1`.
  SetInfo
  /// The value 39, the fact file's `opcode.0x4b1`.
  SetRecruitment
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: GuildOperation) -> Int {
  case value {
    Disband -> 1
    AddRank -> 2
    RemoveRank -> 3
    ModifyRank -> 4
    NominateOrVote -> 5
    Promote -> 6
    Demote -> 7
    Invite -> 8
    Kick -> 9
    Leave -> 10
    RequestRoster -> 11
    RenameRank -> 15
    SetNameplate -> 16
    MakeLeader -> 21
    RenameBankTab -> 22
    SetBankTabRights -> 23
    SetBankMoneyLimit -> 24
    UnlockPerk -> 25
    ActivatePerk -> 26
    SetMessageOfTheDay -> 27
    SetNote -> 28
    SetFlags -> 29
    SetBankRepairLimit -> 30
    RequestBankLog -> 31
    RequestEventLog -> 32
    SetInfo -> 33
    SetRecruitment -> 39
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> GuildOperation {
  case number {
    1 -> Disband
    2 -> AddRank
    3 -> RemoveRank
    4 -> ModifyRank
    5 -> NominateOrVote
    6 -> Promote
    7 -> Demote
    8 -> Invite
    9 -> Kick
    10 -> Leave
    11 -> RequestRoster
    15 -> RenameRank
    16 -> SetNameplate
    21 -> MakeLeader
    22 -> RenameBankTab
    23 -> SetBankTabRights
    24 -> SetBankMoneyLimit
    25 -> UnlockPerk
    26 -> ActivatePerk
    27 -> SetMessageOfTheDay
    28 -> SetNote
    29 -> SetFlags
    30 -> SetBankRepairLimit
    31 -> RequestBankLog
    32 -> RequestEventLog
    33 -> SetInfo
    39 -> SetRecruitment
    other -> Other(other)
  }
}
