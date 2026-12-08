import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type FriendshipRemoved {
  FriendshipRemoved(friendship_id: Int)
}

pub fn encode(_message: FriendshipRemoved) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipRemoved, DecodeError) {
  Error(bit_stream.EndOfData)
}
