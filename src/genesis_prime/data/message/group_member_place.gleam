//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0467 (group_member_place), server to client: where a group member
//// is, and whether it is in the group's instance; the client fails on a member
//// it does not hold. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x467` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_place.{type GroupPlace}
import gleam/result

/// The message's number.
pub const message_id = 0x0467

/// The body of message 0x0467, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupMemberPlace {
  GroupMemberPlace(
    group_id: Int,
    realm_id: Int,
    character_id: Int,
    place: GroupPlace,
    in_instance: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupMemberPlace) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> group_place.write(message.place)
  |> bit_stream.write_unsigned("in_instance", message.in_instance, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupMemberPlace, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(place, reader) <- result.try(group_place.read(reader))
  use #(in_instance, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupMemberPlace(group_id:, realm_id:, character_id:, place:, in_instance:))
}
