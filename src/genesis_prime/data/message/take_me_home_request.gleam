import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type TakeMeHomeRequest {
  TakeMeHomeRequest
}

pub fn encode(_message: TakeMeHomeRequest) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(TakeMeHomeRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
