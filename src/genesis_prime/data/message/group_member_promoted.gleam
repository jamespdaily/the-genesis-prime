//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0447 (group_member_promoted), server to client: a member is made
//// leader: the group id, a 32-bit value the handler does not read and the
//// member's identity; the client raises an event with the member's name and
//// whether it is the player. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x447` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0447

/// The body of message 0x0447, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupMemberPromoted {
  GroupMemberPromoted(
    group_id: Int,
    /// Open: What does the client use this 32-bit value for? The reader reads
    /// it and the handler does not use it.
    unread_value: Int,
    realm_id: Int,
    character_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupMemberPromoted) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.write_unsigned("unread_value", message.unread_value, 32)
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupMemberPromoted, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(unread_value, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupMemberPromoted(group_id:, unread_value:, realm_id:, character_id:))
}
