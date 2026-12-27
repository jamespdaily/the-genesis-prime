//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05F3 (finder_queue_as_group), client to server: the group
//// finder's queue of a group, which its leader sends. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x5f3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/match_type.{type MatchType}
import gleam/result

/// The message's number.
pub const message_id = 0x05F3

/// The body of message 0x05F3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderQueueAsGroup {
  FinderQueueAsGroup(
    match_type: MatchType,
    matching_game_map_ids: List(Int),
    matching_game_type_id: Int,
    queue_flags: Int,
    roles: Int,
    prime_level: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderQueueAsGroup) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "match_type",
    match_type.to_value(message.match_type),
    5,
  )
  |> bit_stream.write_unsigned_array(
    "matching_game_map_ids",
    message.matching_game_map_ids,
    32,
    32,
  )
  |> bit_stream.write_unsigned(
    "matching_game_type_id",
    message.matching_game_type_id,
    14,
  )
  |> bit_stream.write_unsigned("queue_flags", message.queue_flags, 32)
  |> bit_stream.write_unsigned("roles", message.roles, 32)
  |> bit_stream.write_unsigned("prime_level", message.prime_level, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderQueueAsGroup, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(match_type, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let match_type = match_type.from_value(match_type)
  use #(matching_game_map_ids, reader) <- result.try(
    bit_stream.read_unsigned_array(reader, 32, 32),
  )
  use #(matching_game_type_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(queue_flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(roles, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(prime_level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderQueueAsGroup(
    match_type:,
    matching_game_map_ids:,
    matching_game_type_id:,
    queue_flags:,
    roles:,
    prime_level:,
  ))
}
