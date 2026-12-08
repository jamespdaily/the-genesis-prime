//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03C2 (friendship_remove_by_name), client to server: the client
//// asks to remove the entry of the character with this name and realm name
//// from the list of this type; the /unfriend, /unignore and /unrival commands
//// send it when a name is typed, with no check that the entry is listed; the
//// client's writer takes 4 bits of the type, so every type of 0 to 15 can
//// arrive. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x3c2` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03C2

/// The body of message 0x03C2, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipRemoveByName {
  FriendshipRemoveByName(name: String, realm_name: String, friendship_type: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FriendshipRemoveByName,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_wide_text("realm_name", message.realm_name)
  |> bit_stream.write_unsigned("friendship_type", message.friendship_type, 4)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipRemoveByName, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(realm_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(friendship_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    4,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipRemoveByName(name:, realm_name:, friendship_type:))
}
