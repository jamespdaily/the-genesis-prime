//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05DF (finder_queue_joined), server to client: the player is in a
//// queue of the group finder. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x5df` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/match_type.{type MatchType}
import gleam/result

/// The message's number.
pub const message_id = 0x05DF

/// The body of message 0x05DF, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderQueueJoined {
  FinderQueueJoined(
    match_type: MatchType,
    matching_game_map_ids: List(Int),
    matching_game_type_id: Int,
    queue_flags: Int,
    queued_match_type: MatchType,
    as_group: Int,
    time_in_queue_ms: Int,
    average_wait_ms: Int,
    roles: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderQueueJoined) -> Result(BitArray, EncodeError) {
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
  |> bit_stream.write_unsigned(
    "queued_match_type",
    match_type.to_value(message.queued_match_type),
    5,
  )
  |> bit_stream.write_unsigned("as_group", message.as_group, 1)
  |> bit_stream.write_unsigned("time_in_queue_ms", message.time_in_queue_ms, 32)
  |> bit_stream.write_unsigned("average_wait_ms", message.average_wait_ms, 32)
  |> bit_stream.write_unsigned("roles", message.roles, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderQueueJoined, DecodeError) {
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
  use #(queued_match_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    5,
  ))
  let queued_match_type = match_type.from_value(queued_match_type)
  use #(as_group, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(time_in_queue_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(average_wait_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(roles, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderQueueJoined(
    match_type:,
    matching_game_map_ids:,
    matching_game_type_id:,
    queue_flags:,
    queued_match_type:,
    as_group:,
    time_in_queue_ms:,
    average_wait_ms:,
    roles:,
  ))
}
