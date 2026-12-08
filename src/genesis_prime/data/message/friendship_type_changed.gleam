import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type FriendshipTypeChanged {
  FriendshipTypeChanged(friendship_id: Int, friendship_type: Int)
}

pub fn encode(
  _message: FriendshipTypeChanged,
) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipTypeChanged, DecodeError) {
  Error(bit_stream.EndOfData)
}
