import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type PathUnlockRequest {
  PathUnlockRequest(path: Int)
}

pub fn encode(_message: PathUnlockRequest) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(PathUnlockRequest, DecodeError) {
  Ok(PathUnlockRequest(path: 0))
}
