//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05E3 (finder_state), server to client: the player's state in the
//// group finder: its status, its match and the match types it is queued for.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x5e3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/match_type.{type MatchType}
import gleam/result

/// The message's number.
pub const message_id = 0x05E3

/// The body of message 0x05E3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderState {
  FinderState(
    status: Int,
    joined_match_type: MatchType,
    ready_match_type: MatchType,
    queued_battleground: Int,
    queued_dungeon: Int,
    queued_adventure: Int,
    queued_arena: Int,
    queued_warplot: Int,
    queued_rated_battleground: Int,
    queued_open_arena: Int,
    queued_event: Int,
    queued_shiphand: Int,
    queued_world_story: Int,
    queued_prime_level_dungeon: Int,
    queued_prime_level_expedition: Int,
    queued_prime_level_adventure: Int,
    queued_scaled_prime_level_adventure: Int,
    queued_scaled_prime_level_dungeon: Int,
    queued_scaled_prime_level_expedition: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderState) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("status", message.status, 4)
  |> bit_stream.write_unsigned(
    "joined_match_type",
    match_type.to_value(message.joined_match_type),
    5,
  )
  |> bit_stream.write_unsigned(
    "ready_match_type",
    match_type.to_value(message.ready_match_type),
    5,
  )
  |> bit_stream.write_unsigned(
    "queued_battleground",
    message.queued_battleground,
    1,
  )
  |> bit_stream.write_unsigned("queued_dungeon", message.queued_dungeon, 1)
  |> bit_stream.write_unsigned("queued_adventure", message.queued_adventure, 1)
  |> bit_stream.write_unsigned("queued_arena", message.queued_arena, 1)
  |> bit_stream.write_unsigned("queued_warplot", message.queued_warplot, 1)
  |> bit_stream.write_unsigned(
    "queued_rated_battleground",
    message.queued_rated_battleground,
    1,
  )
  |> bit_stream.write_unsigned(
    "queued_open_arena",
    message.queued_open_arena,
    1,
  )
  |> bit_stream.write_unsigned("queued_event", message.queued_event, 1)
  |> bit_stream.write_unsigned("queued_shiphand", message.queued_shiphand, 1)
  |> bit_stream.write_unsigned(
    "queued_world_story",
    message.queued_world_story,
    1,
  )
  |> bit_stream.write_unsigned(
    "queued_prime_level_dungeon",
    message.queued_prime_level_dungeon,
    1,
  )
  |> bit_stream.write_unsigned(
    "queued_prime_level_expedition",
    message.queued_prime_level_expedition,
    1,
  )
  |> bit_stream.write_unsigned(
    "queued_prime_level_adventure",
    message.queued_prime_level_adventure,
    1,
  )
  |> bit_stream.write_unsigned(
    "queued_scaled_prime_level_adventure",
    message.queued_scaled_prime_level_adventure,
    1,
  )
  |> bit_stream.write_unsigned(
    "queued_scaled_prime_level_dungeon",
    message.queued_scaled_prime_level_dungeon,
    1,
  )
  |> bit_stream.write_unsigned(
    "queued_scaled_prime_level_expedition",
    message.queued_scaled_prime_level_expedition,
    1,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderState, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(status, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(joined_match_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    5,
  ))
  let joined_match_type = match_type.from_value(joined_match_type)
  use #(ready_match_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    5,
  ))
  let ready_match_type = match_type.from_value(ready_match_type)
  use #(queued_battleground, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(queued_dungeon, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(queued_adventure, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(queued_arena, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(queued_warplot, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(queued_rated_battleground, reader) <- result.try(
    bit_stream.read_unsigned(reader, 1),
  )
  use #(queued_open_arena, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(queued_event, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(queued_shiphand, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(queued_world_story, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(queued_prime_level_dungeon, reader) <- result.try(
    bit_stream.read_unsigned(reader, 1),
  )
  use #(queued_prime_level_expedition, reader) <- result.try(
    bit_stream.read_unsigned(reader, 1),
  )
  use #(queued_prime_level_adventure, reader) <- result.try(
    bit_stream.read_unsigned(reader, 1),
  )
  use #(queued_scaled_prime_level_adventure, reader) <- result.try(
    bit_stream.read_unsigned(reader, 1),
  )
  use #(queued_scaled_prime_level_dungeon, reader) <- result.try(
    bit_stream.read_unsigned(reader, 1),
  )
  use #(queued_scaled_prime_level_expedition, reader) <- result.try(
    bit_stream.read_unsigned(reader, 1),
  )
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderState(
    status:,
    joined_match_type:,
    ready_match_type:,
    queued_battleground:,
    queued_dungeon:,
    queued_adventure:,
    queued_arena:,
    queued_warplot:,
    queued_rated_battleground:,
    queued_open_arena:,
    queued_event:,
    queued_shiphand:,
    queued_world_story:,
    queued_prime_level_dungeon:,
    queued_prime_level_expedition:,
    queued_prime_level_adventure:,
    queued_scaled_prime_level_adventure:,
    queued_scaled_prime_level_dungeon:,
    queued_scaled_prime_level_expedition:,
  ))
}
