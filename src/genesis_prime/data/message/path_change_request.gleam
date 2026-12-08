import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type PathChangeRequest {
  PathChangeRequest(path: Int, pays_to_skip_cooldown: Int)
}

pub fn encode(_message: PathChangeRequest) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(PathChangeRequest, DecodeError) {
  Ok(PathChangeRequest(path: 0, pays_to_skip_cooldown: 0))
}
