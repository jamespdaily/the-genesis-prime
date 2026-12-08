import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/housing_residence.{type HousingResidence}

pub type HousingResidences {
  HousingResidences(residences: List(HousingResidence))
}

pub fn encode(_message: HousingResidences) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(HousingResidences, DecodeError) {
  Error(bit_stream.EndOfData)
}
