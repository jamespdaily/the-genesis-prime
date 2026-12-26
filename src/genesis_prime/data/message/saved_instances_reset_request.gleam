//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07B4 (saved_instances_reset_request), client to server: the slash
//// command /resetinstances: reset all my saved instances; an empty body. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x7b4` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x07B4

/// The body of message 0x07B4, which is empty.
pub type SavedInstancesResetRequest {
  SavedInstancesResetRequest
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  _message: SavedInstancesResetRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(SavedInstancesResetRequest, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(SavedInstancesResetRequest)
}
