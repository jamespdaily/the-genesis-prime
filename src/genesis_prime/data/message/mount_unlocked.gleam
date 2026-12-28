//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0129 (mount_unlocked), server to client: the player gained a
//// mount: the client writes the chat line of a new collectible and raises
//// MountUnlocked, on which the collection window reads its list again; it adds
//// nothing to the ability book, and an id with no Spell4 row is read without a
//// check. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x129` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0129

/// The body of message 0x0129, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MountUnlocked {
  MountUnlocked(spell4_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: MountUnlocked) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("spell4_id", message.spell4_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(MountUnlocked, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(spell4_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(MountUnlocked(spell4_id:))
}
