import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type FriendshipRemoveByIdentity {
  FriendshipRemoveByIdentity(
    realm_id: Int,
    character_id: Int,
    friendship_type: Int,
  )
}

pub fn encode(
  _message: FriendshipRemoveByIdentity,
) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(
  _body: BitArray,
) -> Result(FriendshipRemoveByIdentity, DecodeError) {
  Error(bit_stream.EndOfData)
}
