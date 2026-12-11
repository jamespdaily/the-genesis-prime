//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0177 (toggle_weapons), client to server: the player pressed the
//// ToggleWeapons key: 1 sheathes the weapon and 0 draws it; the client has
//// already applied it to its own unit. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x177` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0177

/// The body of message 0x0177, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ToggleWeapons {
  ToggleWeapons(sheathe: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ToggleWeapons) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("sheathe", message.sheathe, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ToggleWeapons, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(sheathe, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ToggleWeapons(sheathe:))
}
