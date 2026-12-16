//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03B3 (friendship_add_by_identity), client to server: the client
//// adds the character with this realm and id to its friendship lists, as the
//// type (0 Friend, 1 Ignore, 3 Rival, 8 Account) and a note; the client has
//// checked the note against text rule 12 before it sends, and its writer takes
//// 4 bits of the type, so every type of 0 to 15 can arrive. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3b3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03B3

/// The body of message 0x03B3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipAddByIdentity {
  FriendshipAddByIdentity(
    realm_id: Int,
    character_id: Int,
    friendship_type: Int,
    note: String,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FriendshipAddByIdentity,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_unsigned("friendship_type", message.friendship_type, 4)
  |> bit_stream.write_wide_text("note", message.note)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipAddByIdentity, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(friendship_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    4,
  ))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipAddByIdentity(realm_id:, character_id:, friendship_type:, note:))
}
