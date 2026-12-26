//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of ChatChannelAction that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type ChatChannelAction {
  /// The value 1, the fact file's `lua.ChatSystemLib.ChatChannelAction`.
  PassOwner
  /// The value 2, the fact file's `lua.ChatSystemLib.ChatChannelAction`.
  AddModerator
  /// The value 3, the fact file's `lua.ChatSystemLib.ChatChannelAction`.
  RemoveModerator
  /// The value 4, the fact file's `lua.ChatSystemLib.ChatChannelAction`.
  Muted
  /// The value 5, the fact file's `lua.ChatSystemLib.ChatChannelAction`.
  Unmuted
  /// The value 6, the fact file's `lua.ChatSystemLib.ChatChannelAction`.
  Kicked
  /// The value 8, the fact file's `lua.ChatSystemLib.ChatChannelAction`.
  AddPassword
  /// The value 9, the fact file's `lua.ChatSystemLib.ChatChannelAction`.
  RemovePassword
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: ChatChannelAction) -> Int {
  case value {
    PassOwner -> 1
    AddModerator -> 2
    RemoveModerator -> 3
    Muted -> 4
    Unmuted -> 5
    Kicked -> 6
    AddPassword -> 8
    RemovePassword -> 9
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> ChatChannelAction {
  case number {
    1 -> PassOwner
    2 -> AddModerator
    3 -> RemoveModerator
    4 -> Muted
    5 -> Unmuted
    6 -> Kicked
    8 -> AddPassword
    9 -> RemovePassword
    other -> Other(other)
  }
}
