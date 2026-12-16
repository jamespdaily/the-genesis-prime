//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0405 (group_add), server to client: a member joins the player's
//// group: the group id, a 32-bit value the handler does not read and the
//// member; the client raises Group_Add with the member's name. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x405` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_member.{type GroupMember}
import gleam/result

/// The message's number.
pub const message_id = 0x0405

/// The body of message 0x0405, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupAdd {
  GroupAdd(
    group_id: Int,
    /// Open: What does the client use this 32-bit value for? The reader reads
    /// it and the handler does not use it.
    unread_value: Int,
    member: GroupMember,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupAdd) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.write_unsigned("unread_value", message.unread_value, 32)
  |> group_member.write(message.member)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupAdd, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(unread_value, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(member, reader) <- result.try(group_member.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupAdd(group_id:, unread_value:, member:))
}
