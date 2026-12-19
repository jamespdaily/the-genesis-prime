import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x07CE

pub type RewardTrackClaimRequest {
  RewardTrackClaimRequest(reward_id: Int, choice_index: Int)
}

pub fn encode(
  _message: RewardTrackClaimRequest,
) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(RewardTrackClaimRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
