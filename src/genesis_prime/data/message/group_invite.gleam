//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0416 (group_invite), client to server: the client invites a
//// character to its group by name and realm name (empty for the player's own
//// realm); it sends nothing when the name is empty, and it has no limit of its
//// own on the name's length beyond the 32,767 units its 15-bit count can hold.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x416` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0416

/// The body of message 0x0416, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupInvite {
  GroupInvite(name: String, realm_name: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupInvite) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_wide_text("realm_name", message.realm_name)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupInvite, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(realm_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupInvite(name:, realm_name:))
}
