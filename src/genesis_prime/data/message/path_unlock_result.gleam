import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub type PathUnlockResult {
  PathUnlockResult(result: Int, unlocked_paths: Int)
}

pub fn encode(_message: PathUnlockResult) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(PathUnlockResult, DecodeError) {
  Ok(PathUnlockResult(result: 0, unlocked_paths: 0))
}
