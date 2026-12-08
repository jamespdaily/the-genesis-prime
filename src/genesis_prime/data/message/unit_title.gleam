import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type UnitTitle {
  UnitTitle(unit_id: Int, title_id: Int)
}

pub fn encode(_message: UnitTitle) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(UnitTitle, DecodeError) {
  Error(bit_stream.EndOfData)
}
