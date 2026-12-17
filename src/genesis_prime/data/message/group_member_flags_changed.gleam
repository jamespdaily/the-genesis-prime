//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0437 (group_member_flags_changed), server to client: a member's
//// flags changed: the group id, the member's index, the member's identity, the
//// whole flags word and a bit that says the change comes from a promotion; the
//// client raises an event with the member index plus 1, that bit and the
//// changed flags. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x437` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0437

/// The body of message 0x0437, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupMemberFlagsChanged {
  GroupMemberFlagsChanged(
    group_id: Int,
    member_index: Int,
    realm_id: Int,
    character_id: Int,
    member_flags: Int,
    from_promotion: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: GroupMemberFlagsChanged,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.write_unsigned("member_index", message.member_index, 32)
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_unsigned("member_flags", message.member_flags, 32)
  |> bit_stream.write_unsigned("from_promotion", message.from_promotion, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupMemberFlagsChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(member_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(member_flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(from_promotion, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupMemberFlagsChanged(
    group_id:,
    member_index:,
    realm_id:,
    character_id:,
    member_flags:,
    from_promotion:,
  ))
}
