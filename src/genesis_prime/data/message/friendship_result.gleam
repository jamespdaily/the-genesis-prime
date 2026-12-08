import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type FriendshipResult {
  FriendshipResult(name: String, result: Int)
}

pub fn encode(_message: FriendshipResult) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipResult, DecodeError) {
  Error(bit_stream.EndOfData)
}
