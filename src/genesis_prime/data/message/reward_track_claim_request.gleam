//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07CE (reward_track_claim_request), client to server: the client
//// claims one milestone of a reward track: the RewardTrackRewards id of the
//// reward the track holds for that milestone and the choice index (0xFFFFFFFF
//// when the reward has no choices, 0 when it has one, else the index the
//// player picked); the client sends it only when RewardTrackCanClaim holds
//// (opcode.0x7ce.answer), and shows its own error 0x8c for an index past the
//// choices. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x7ce` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x07CE

/// The body of message 0x07CE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RewardTrackClaimRequest {
  RewardTrackClaimRequest(reward_id: Int, choice_index: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: RewardTrackClaimRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("reward_id", message.reward_id, 14)
  |> bit_stream.write_unsigned("choice_index", message.choice_index, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RewardTrackClaimRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(reward_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(choice_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RewardTrackClaimRequest(reward_id:, choice_index:))
}
