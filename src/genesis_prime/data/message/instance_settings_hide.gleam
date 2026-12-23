//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00D3 (instance_settings_hide), server to client: hides the
//// instance settings dialog; the client closes it by itself only for a type 1
//// portal. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0xd3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00D3

/// The body of message 0x00D3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type InstanceSettingsHide {
  InstanceSettingsHide(unread_1: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: InstanceSettingsHide) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unread_1", message.unread_1, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(InstanceSettingsHide, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unread_1, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(InstanceSettingsHide(unread_1:))
}
