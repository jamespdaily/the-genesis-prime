//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of ChatChannelResult that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type ChatChannelResult {
  /// The value 1, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  DoesntExist
  /// The value 2, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  BadPassword
  /// The value 3, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  NoPermissions
  /// The value 5, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  Muted
  /// The value 6, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  Throttled
  /// The value 8, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  NotInGroup
  /// The value 11, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  NotGuildOfficer
  /// The value 12, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  AlreadyMember
  /// The value 13, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  BadName
  /// The value 14, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  NotMember
  /// The value 17, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  InvalidMessageText
  /// The value 18, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  InvalidPasswordText
  /// The value 20, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  InvalidCharacterName
  /// The value 23, the fact file's `lua.ChatSystemLib.ChatChannelResult`.
  TooManyCustomChannels
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: ChatChannelResult) -> Int {
  case value {
    DoesntExist -> 1
    BadPassword -> 2
    NoPermissions -> 3
    Muted -> 5
    Throttled -> 6
    NotInGroup -> 8
    NotGuildOfficer -> 11
    AlreadyMember -> 12
    BadName -> 13
    NotMember -> 14
    InvalidMessageText -> 17
    InvalidPasswordText -> 18
    InvalidCharacterName -> 20
    TooManyCustomChannels -> 23
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> ChatChannelResult {
  case number {
    1 -> DoesntExist
    2 -> BadPassword
    3 -> NoPermissions
    5 -> Muted
    6 -> Throttled
    8 -> NotInGroup
    11 -> NotGuildOfficer
    12 -> AlreadyMember
    13 -> BadName
    14 -> NotMember
    17 -> InvalidMessageText
    18 -> InvalidPasswordText
    20 -> InvalidCharacterName
    23 -> TooManyCustomChannels
    other -> Other(other)
  }
}
