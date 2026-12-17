//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of GuildOperation that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type GuildOperation {
  /// The value 1, the fact file's `opcode.0x4b1`.
  Disband
  /// The value 8, the fact file's `opcode.0x4b1`.
  Invite
  /// The value 9, the fact file's `opcode.0x4b1`.
  Kick
  /// The value 10, the fact file's `opcode.0x4b1`.
  Leave
  /// The value 11, the fact file's `opcode.0x4b1`.
  RequestRoster
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: GuildOperation) -> Int {
  case value {
    Disband -> 1
    Invite -> 8
    Kick -> 9
    Leave -> 10
    RequestRoster -> 11
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> GuildOperation {
  case number {
    1 -> Disband
    8 -> Invite
    9 -> Kick
    10 -> Leave
    11 -> RequestRoster
    other -> Other(other)
  }
}
