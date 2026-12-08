//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01AA (path_experience), server to client: the new total
//// experience of the player's current path, one 32-bit value: the client
//// stores it, recomputes the path level from PathLevel, raises UpdatePathXp
//// with the gain it works out from the old total and PathLevelUp when the
//// level rises; it needs a path (0x06BC) but not a player; that the value is a
//// total and not a gain is read from the store and the delta computation, not
//// run (opcode.0x1aa). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x1aa` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01AA

/// The body of message 0x01AA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathExperience {
  PathExperience(total: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathExperience) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("total", message.total, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathExperience, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(total, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathExperience(total:))
}
