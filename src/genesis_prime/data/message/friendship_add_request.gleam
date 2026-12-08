import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type FriendshipAddRequest {
  FriendshipAddRequest(
    target_name: String,
    realm_name: String,
    friendship_type: Int,
    note: String,
  )
}

pub fn encode(_message: FriendshipAddRequest) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipAddRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
