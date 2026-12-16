//// A stub that compiles: the codec of message 0x03BB is not written yet, so it
//// encodes no bytes and decodes none.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x03BB

pub type FriendshipInviteRemoved {
  FriendshipInviteRemoved(invite_id: Int)
}

pub fn encode(_message: FriendshipInviteRemoved) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipInviteRemoved, DecodeError) {
  Error(bit_stream.EndOfData)
}
