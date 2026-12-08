import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type HousingResult {
  HousingResult(realm: Int, field_2: Int, name: String, result: Int)
}

pub fn encode(_message: HousingResult) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(HousingResult, DecodeError) {
  Error(bit_stream.EndOfData)
}
