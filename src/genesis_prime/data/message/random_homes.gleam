//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0527 (random_homes), server to client: random homes, which
//// replace the list the client holds; a count of 0 empties it (opcode.0x527).
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x527` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/random_home.{type RandomHome}
import gleam/result

/// The message's number.
pub const message_id = 0x0527

/// The body of message 0x0527, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RandomHomes {
  RandomHomes(homes: List(RandomHome))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RandomHomes) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array("homes", message.homes, 32, random_home.write)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RandomHomes, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(homes, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    random_home.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RandomHomes(homes:))
}
