//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x078F (daily_login_rewards_request), client to server: the
//// client's claim of the daily login rewards; its body is empty. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x78f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x078F

/// The body of message 0x078F, which is empty.
pub type DailyLoginRewardsRequest {
  DailyLoginRewardsRequest
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  _message: DailyLoginRewardsRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(DailyLoginRewardsRequest, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(DailyLoginRewardsRequest)
}
