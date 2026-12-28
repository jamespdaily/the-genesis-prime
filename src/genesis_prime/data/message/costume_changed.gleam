//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00D8 (costume_changed), server to client: one costume of the
//// player, which the client keeps in place of the one at its index; it draws
//// nothing. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0xd8` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/costume_entry.{type CostumeEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x00D8

/// The body of message 0x00D8, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CostumeChanged {
  CostumeChanged(costume: CostumeEntry)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CostumeChanged) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> costume_entry.write(message.costume)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CostumeChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(costume, reader) <- result.try(costume_entry.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CostumeChanged(costume:))
}
