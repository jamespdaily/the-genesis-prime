//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x041F (group_invited), server to client: an invite to a group: the
//// invite id the client stores for its answer, the member index of the group's
//// leader, the member index of the inviter (the client shows that member's
//// name, and an index past the list shows an empty name) and the members'
//// details. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x41f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_character.{type GroupCharacter}
import gleam/result

/// The message's number.
pub const message_id = 0x041F

/// The body of message 0x041F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupInvited {
  GroupInvited(
    invite_id: Int,
    leader_index: Int,
    inviter_index: Int,
    members: List(GroupCharacter),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupInvited) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("invite_id", message.invite_id, 64)
  |> bit_stream.write_unsigned("leader_index", message.leader_index, 32)
  |> bit_stream.write_unsigned("inviter_index", message.inviter_index, 32)
  |> bit_stream.write_length("member_count", message.members, 32)
  |> bit_stream.write_array_like(
    "members",
    message.members,
    message.members,
    group_character.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupInvited, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(invite_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(leader_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(inviter_index, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(member_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(members, reader) <- result.try(bit_stream.read_array_counted(
    reader,
    member_count,
    group_character.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupInvited(invite_id:, leader_index:, inviter_index:, members:))
}
