import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type HousingBasics {
  HousingBasics(residence_id: Int, field_2: Int, privacy: Int)
}

pub fn encode(_message: HousingBasics) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(HousingBasics, DecodeError) {
  Error(bit_stream.EndOfData)
}
