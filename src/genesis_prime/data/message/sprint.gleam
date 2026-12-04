//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x017E (sprint), client to server: the player starts (1) or stops
//// (0) a sprint: sent at the Run setting while the sprint key and a movement
//// key are held, and at its release; at the Sprint setting out of combat the
//// client sends none. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x17e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x017E

/// The body of message 0x017E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type Sprint {
  Sprint(start: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: Sprint) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("start", message.start, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(Sprint, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(start, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(Sprint(start:))
}
