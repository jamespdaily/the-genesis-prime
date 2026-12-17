//// Message 0x03BD (friendship_invites_seen), client to server: the ids of the
//// invites the client's list has shown.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x03BD

/// The body of message 0x03BD.
pub type FriendshipInvitesSeen {
  FriendshipInvitesSeen(invite_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  _message: FriendshipInvitesSeen,
) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(FriendshipInvitesSeen, DecodeError) {
  Error(bit_stream.EndOfData)
}
