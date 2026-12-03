//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of FriendshipPresence that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type FriendshipPresence {
  /// The value 0, the fact file's `lua.FriendshipLib.AccountPresenceState`.
  Available
  /// The value 1, the fact file's `lua.FriendshipLib.AccountPresenceState`.
  Away
  /// The value 2, the fact file's `lua.FriendshipLib.AccountPresenceState`.
  Busy
  /// The value 3, the fact file's `lua.FriendshipLib.AccountPresenceState`.
  Invisible
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: FriendshipPresence) -> Int {
  case value {
    Available -> 0
    Away -> 1
    Busy -> 2
    Invisible -> 3
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> FriendshipPresence {
  case number {
    0 -> Available
    1 -> Away
    2 -> Busy
    3 -> Invisible
    other -> Other(other)
  }
}
