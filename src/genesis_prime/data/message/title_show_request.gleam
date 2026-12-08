import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type TitleShowRequest {
  TitleShowRequest(title_id: Int)
}

pub fn encode(_message: TitleShowRequest) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(TitleShowRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
