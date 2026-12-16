//// A stub that compiles: the codec of message 0x03BC is not written yet, so it
//// encodes no bytes and decodes none.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_invite_answer.{type FriendshipInviteAnswer}

/// The message's number.
pub const message_id = 0x03BC

pub type FriendshipInviteResponse {
  FriendshipInviteResponse(invite_id: Int, response: FriendshipInviteAnswer)
}

pub fn encode(_message: FriendshipInviteResponse) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipInviteResponse, DecodeError) {
  Error(bit_stream.EndOfData)
}
