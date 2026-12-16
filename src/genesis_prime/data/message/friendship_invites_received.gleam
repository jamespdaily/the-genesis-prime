//// A stub that compiles: the codec of message 0x03BA is not written yet, so it
//// encodes no bytes and decodes none.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_invite.{type FriendshipInvite}

/// The message's number.
pub const message_id = 0x03BA

pub type FriendshipInvitesReceived {
  FriendshipInvitesReceived(invites: List(FriendshipInvite))
}

pub fn encode(_message: FriendshipInvitesReceived) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipInvitesReceived, DecodeError) {
  Error(bit_stream.EndOfData)
}
