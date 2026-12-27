//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03C8 (friendship_set_note_by_name), client to server: the client
//// sets the note of a friend it names, which /friendNote sends; the client has
//// checked the note against text rule 12 before it sends, and raises result 10
//// itself when it fails. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x3c8` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03C8

/// The body of message 0x03C8, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipSetNoteByName {
  FriendshipSetNoteByName(name: String, realm_name: String, note: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FriendshipSetNoteByName,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_wide_text("realm_name", message.realm_name)
  |> bit_stream.write_wide_text("note", message.note)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipSetNoteByName, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(realm_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipSetNoteByName(name:, realm_name:, note:))
}
