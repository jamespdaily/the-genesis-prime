import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type FriendshipRemoveByName {
  FriendshipRemoveByName(name: String, realm_name: String, friendship_type: Int)
}

pub fn encode(
  _message: FriendshipRemoveByName,
) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipRemoveByName, DecodeError) {
  Error(bit_stream.EndOfData)
}
