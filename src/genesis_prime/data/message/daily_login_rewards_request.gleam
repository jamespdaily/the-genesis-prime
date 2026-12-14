//// STUB: replaced by the module `tools/generate_messages` writes from the schema's
//// message 0x078F, the client's claim of the daily login rewards.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x078F

pub type DailyLoginRewardsRequest {
  DailyLoginRewardsRequest
}

pub fn encode(
  _message: DailyLoginRewardsRequest,
) -> Result(BitArray, EncodeError) {
  Ok(<<0>>)
}

pub fn decode(_body: BitArray) -> Result(DailyLoginRewardsRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
