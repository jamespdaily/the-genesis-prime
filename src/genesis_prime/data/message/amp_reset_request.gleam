//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0151 (amp_reset_request), client to server: the request to reset
//// AMPs: the active action set, the reset type (0 Full, 1 Section, 2 Single)
//// and the id (a category for a Section, an AMP for a Single), which the
//// client sends only when the reset costs credits, and never in combat, with
//// no player, during the Update Action Set cast, for a type above 2, or for a
//// Section or Single with no row; no recording and no retail capture holds
//// this message, so the layout is the writer's and is checked by round trip
//// only. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x151` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0151

/// The body of message 0x0151, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AmpResetRequest {
  AmpResetRequest(action_set_index: Int, reset_type: Int, id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AmpResetRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("action_set_index", message.action_set_index, 3)
  |> bit_stream.write_unsigned("reset_type", message.reset_type, 3)
  |> bit_stream.write_unsigned("id", message.id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AmpResetRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(action_set_index, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    3,
  ))
  use #(reset_type, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AmpResetRequest(action_set_index:, reset_type:, id:))
}
