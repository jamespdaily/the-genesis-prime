import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type OwnedTitleUpdate {
  OwnedTitleUpdate(title_id: Int, already_owned: Int, revoked: Int)
}

pub fn encode(_message: OwnedTitleUpdate) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(OwnedTitleUpdate, DecodeError) {
  Error(bit_stream.EndOfData)
}
