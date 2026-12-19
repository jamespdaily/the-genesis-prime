import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x07D5

pub type RewardTrackProgress {
  RewardTrackProgress(
    reward_track_id: Int,
    points: Int,
    claimed_milestones: Int,
    field_4: Int,
    active: Int,
  )
}

pub fn encode(_message: RewardTrackProgress) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(RewardTrackProgress, DecodeError) {
  Error(bit_stream.EndOfData)
}
