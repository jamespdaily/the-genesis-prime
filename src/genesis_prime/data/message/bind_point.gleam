//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x016D (bind_point), server to client: the character's bind point
//// is now this BindPoint id: the client stores it as the one the Stuck window
//// and the recall button read (the login's 0x25E carries the same field), and
//// starts its bind tutorial; it shows no text and raises no event. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x16d` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x016D

/// The body of message 0x016D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type BindPoint {
  BindPoint(bind_point_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: BindPoint) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("bind_point_id", message.bind_point_id, 16)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(BindPoint, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(bind_point_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    16,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(BindPoint(bind_point_id:))
}
