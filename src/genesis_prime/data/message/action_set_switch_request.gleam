//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0174 (action_set_switch_request), client to server: the request
//// to switch the active action set: the set asked for, 0 to 3, which the
//// client sends only for a set that is open and not active, out of combat and
//// outside a PvP-restricted place; it changes nothing until the 0x0175
//// answers; no recording and no retail capture holds this message, so the
//// layout is the writer's and is checked by round trip only. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x174` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0174

/// The body of message 0x0174, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ActionSetSwitchRequest {
  ActionSetSwitchRequest(action_set_index: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ActionSetSwitchRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("action_set_index", message.action_set_index, 3)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ActionSetSwitchRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(action_set_index, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    3,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ActionSetSwitchRequest(action_set_index:))
}
