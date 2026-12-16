//// A stub that compiles: the codec of message 0x03B3 is not written yet, so it
//// encodes no bytes and decodes none.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x03B3

pub type FriendshipAddByIdentity {
  FriendshipAddByIdentity(realm_id: Int, character_id: Int, friendship_type: Int, note: String)
}

pub fn encode(_message: FriendshipAddByIdentity) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipAddByIdentity, DecodeError) {
  Error(bit_stream.EndOfData)
}
