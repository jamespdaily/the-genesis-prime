//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x010C (holomark_visibility), client to server: the client says
//// which parts of the guild holomark the player shows: the left, the right and
//// the back one hidden, and the near distance. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x10c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x010C

/// The body of message 0x010C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HolomarkVisibility {
  HolomarkVisibility(hide_left: Int, hide_right: Int, hide_back: Int, near: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HolomarkVisibility) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("hide_left", message.hide_left, 1)
  |> bit_stream.write_unsigned("hide_right", message.hide_right, 1)
  |> bit_stream.write_unsigned("hide_back", message.hide_back, 1)
  |> bit_stream.write_unsigned("near", message.near, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HolomarkVisibility, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(hide_left, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(hide_right, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(hide_back, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(near, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HolomarkVisibility(hide_left:, hide_right:, hide_back:, near:))
}
