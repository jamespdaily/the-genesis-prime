//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0802 (cancel_buff), client to server: the client asks to end a
//// buff by right-clicking its icon on the target frame, whose unit is any the
//// player targets: the server's cast id of the cast that applied it, sent only
//// for a spell of class 14 or 36 (and, for a method 10 cast, only when the
//// player is its primary target); the client reads no answer. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x802` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0802

/// The body of message 0x0802, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CancelBuff {
  CancelBuff(cast_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CancelBuff) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("cast_id", message.cast_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CancelBuff, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(cast_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CancelBuff(cast_id:))
}
