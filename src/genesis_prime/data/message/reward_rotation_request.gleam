//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07CC (reward_rotation_request), client to server: the client asks
//// for the reward rotation of one content type (0 to 6; the MatchMaker window
//// asks for all seven, and a read of an expired rotation asks again at most
//// once a second for each type), which the server answers with message 0x07CA.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x7cc` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x07CC

/// The body of message 0x07CC, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RewardRotationRequest {
  RewardRotationRequest(content_type: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RewardRotationRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_below(
    "content_type",
    message.content_type,
    32,
    7,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RewardRotationRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(content_type, reader) <- result.try(bit_stream.read_unsigned_below(
    reader,
    "content_type",
    32,
    7,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RewardRotationRequest(content_type:))
}
