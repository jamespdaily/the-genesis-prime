import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type PathExperience {
  PathExperience(total: Int)
}

pub fn encode(_message: PathExperience) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(PathExperience, DecodeError) {
  Ok(PathExperience(total: 0))
}
