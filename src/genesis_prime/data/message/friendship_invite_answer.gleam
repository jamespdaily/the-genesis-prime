//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of FriendshipInviteAnswer that `schema.toml` names, each with
//// the evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type FriendshipInviteAnswer {
  /// The value 0, the fact file's `lua.FriendshipLib.FriendshipResponse`.
  Mutual
  /// The value 1, the fact file's `lua.FriendshipLib.FriendshipResponse`.
  Accept
  /// The value 2, the fact file's `lua.FriendshipLib.FriendshipResponse`.
  Decline
  /// The value 3, the fact file's `lua.FriendshipLib.FriendshipResponse`.
  Ignore
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: FriendshipInviteAnswer) -> Int {
  case value {
    Mutual -> 0
    Accept -> 1
    Decline -> 2
    Ignore -> 3
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> FriendshipInviteAnswer {
  case number {
    0 -> Mutual
    1 -> Accept
    2 -> Decline
    3 -> Ignore
    other -> Other(other)
  }
}
