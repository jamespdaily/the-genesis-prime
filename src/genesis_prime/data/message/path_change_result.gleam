import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type PathChangeResult {
  PathChangeResult(result: Int)
}

pub fn encode(_message: PathChangeResult) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(PathChangeResult, DecodeError) {
  Ok(PathChangeResult(result: 0))
}
