//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0469 (group_member_positions), server to client: where group
//// members of one world stand, for the map and minimap: the identities, then
//// each member's position, flags and WorldZone id in their order. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x469` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_identity.{type GroupIdentity}
import genesis_prime/data/message/group_position.{type GroupPosition}
import gleam/result

/// The message's number.
pub const message_id = 0x0469

/// The body of message 0x0469, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupMemberPositions {
  GroupMemberPositions(
    group_id: Int,
    world_id: Int,
    members: List(GroupIdentity),
    positions: List(GroupPosition),
    world_zone_ids: List(Int),
    flags: List(Int),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupMemberPositions) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.write_unsigned("world_id", message.world_id, 15)
  |> bit_stream.write_array(
    "members",
    message.members,
    32,
    group_identity.write,
  )
  |> bit_stream.write_array_like(
    "positions",
    message.positions,
    message.members,
    group_position.write,
  )
  |> bit_stream.write_unsigned_array_like(
    "world_zone_ids",
    message.world_zone_ids,
    message.members,
    32,
  )
  |> bit_stream.write_unsigned_array_like(
    "flags",
    message.flags,
    message.members,
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupMemberPositions, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(world_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(members, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    group_identity.read,
  ))
  use #(positions, reader) <- result.try(bit_stream.read_array_like(
    reader,
    members,
    group_position.read,
  ))
  use #(world_zone_ids, reader) <- result.try(
    bit_stream.read_unsigned_array_like(reader, members, 32),
  )
  use #(flags, reader) <- result.try(bit_stream.read_unsigned_array_like(
    reader,
    members,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupMemberPositions(
    group_id:,
    world_id:,
    members:,
    positions:,
    world_zone_ids:,
    flags:,
  ))
}
