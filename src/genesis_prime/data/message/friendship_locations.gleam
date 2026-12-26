//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03C0 (friendship_locations), server to client: the zones of
//// friends, the answer to 0x3bf: a count, that many friendship ids, then as
//// many zone ids; the client keeps each held entry's zone and raises
//// FriendshipLocation. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x3c0` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03C0

/// The body of message 0x03C0, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipLocations {
  FriendshipLocations(friendship_ids: List(Int), world_zone_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FriendshipLocations) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_array(
    "friendship_ids",
    message.friendship_ids,
    16,
    64,
  )
  |> bit_stream.write_unsigned_array_like(
    "world_zone_ids",
    message.world_zone_ids,
    message.friendship_ids,
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipLocations, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(friendship_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    16,
    64,
  ))
  use #(world_zone_ids, reader) <- result.try(
    bit_stream.read_unsigned_array_like(reader, friendship_ids, 32),
  )
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipLocations(friendship_ids:, world_zone_ids:))
}
