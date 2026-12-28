//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05D9 (finder_penalties), server to client: the player's queue
//// penalties, the time left of one for each match type in
//// MatchMakingLib.MatchType's order, 0 for none. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x5d9` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x05D9

/// The body of message 0x05D9, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderPenalties {
  FinderPenalties(
    battleground_ms: Int,
    dungeon_ms: Int,
    adventure_ms: Int,
    arena_ms: Int,
    warplot_ms: Int,
    rated_battleground_ms: Int,
    open_arena_ms: Int,
    event_ms: Int,
    shiphand_ms: Int,
    world_story_ms: Int,
    prime_level_dungeon_ms: Int,
    prime_level_expedition_ms: Int,
    prime_level_adventure_ms: Int,
    scaled_prime_level_adventure_ms: Int,
    scaled_prime_level_dungeon_ms: Int,
    scaled_prime_level_expedition_ms: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderPenalties) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("battleground_ms", message.battleground_ms, 31)
  |> bit_stream.write_unsigned("dungeon_ms", message.dungeon_ms, 31)
  |> bit_stream.write_unsigned("adventure_ms", message.adventure_ms, 31)
  |> bit_stream.write_unsigned("arena_ms", message.arena_ms, 31)
  |> bit_stream.write_unsigned("warplot_ms", message.warplot_ms, 31)
  |> bit_stream.write_unsigned(
    "rated_battleground_ms",
    message.rated_battleground_ms,
    31,
  )
  |> bit_stream.write_unsigned("open_arena_ms", message.open_arena_ms, 31)
  |> bit_stream.write_unsigned("event_ms", message.event_ms, 31)
  |> bit_stream.write_unsigned("shiphand_ms", message.shiphand_ms, 31)
  |> bit_stream.write_unsigned("world_story_ms", message.world_story_ms, 31)
  |> bit_stream.write_unsigned(
    "prime_level_dungeon_ms",
    message.prime_level_dungeon_ms,
    31,
  )
  |> bit_stream.write_unsigned(
    "prime_level_expedition_ms",
    message.prime_level_expedition_ms,
    31,
  )
  |> bit_stream.write_unsigned(
    "prime_level_adventure_ms",
    message.prime_level_adventure_ms,
    31,
  )
  |> bit_stream.write_unsigned(
    "scaled_prime_level_adventure_ms",
    message.scaled_prime_level_adventure_ms,
    31,
  )
  |> bit_stream.write_unsigned(
    "scaled_prime_level_dungeon_ms",
    message.scaled_prime_level_dungeon_ms,
    31,
  )
  |> bit_stream.write_unsigned(
    "scaled_prime_level_expedition_ms",
    message.scaled_prime_level_expedition_ms,
    31,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderPenalties, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(battleground_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    31,
  ))
  use #(dungeon_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 31))
  use #(adventure_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 31))
  use #(arena_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 31))
  use #(warplot_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 31))
  use #(rated_battleground_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    31,
  ))
  use #(open_arena_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    31,
  ))
  use #(event_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 31))
  use #(shiphand_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 31))
  use #(world_story_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    31,
  ))
  use #(prime_level_dungeon_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    31,
  ))
  use #(prime_level_expedition_ms, reader) <- result.try(
    bit_stream.read_unsigned(reader, 31),
  )
  use #(prime_level_adventure_ms, reader) <- result.try(
    bit_stream.read_unsigned(reader, 31),
  )
  use #(scaled_prime_level_adventure_ms, reader) <- result.try(
    bit_stream.read_unsigned(reader, 31),
  )
  use #(scaled_prime_level_dungeon_ms, reader) <- result.try(
    bit_stream.read_unsigned(reader, 31),
  )
  use #(scaled_prime_level_expedition_ms, reader) <- result.try(
    bit_stream.read_unsigned(reader, 31),
  )
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderPenalties(
    battleground_ms:,
    dungeon_ms:,
    adventure_ms:,
    arena_ms:,
    warplot_ms:,
    rated_battleground_ms:,
    open_arena_ms:,
    event_ms:,
    shiphand_ms:,
    world_story_ms:,
    prime_level_dungeon_ms:,
    prime_level_expedition_ms:,
    prime_level_adventure_ms:,
    scaled_prime_level_adventure_ms:,
    scaled_prime_level_dungeon_ms:,
    scaled_prime_level_expedition_ms:,
  ))
}
