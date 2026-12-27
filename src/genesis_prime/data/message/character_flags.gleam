//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00FE (character_flags), server to client: the player's character
//// flags, stored whole; bit 1 says friend requests are blocked. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0xfe` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00FE

/// The body of message 0x00FE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CharacterFlags {
  CharacterFlags(flags: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CharacterFlags) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("flags", message.flags, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CharacterFlags, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CharacterFlags(flags:))
}
