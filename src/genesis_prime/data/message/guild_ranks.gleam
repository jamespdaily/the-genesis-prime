//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04C5 (guild_ranks), server to client: the ten rank slots of a
//// guild: its identity and ten ranks; the client replaces the guild's ranks
//// and raises GuildChange. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x4c5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_rank.{type GuildRank}
import gleam/result

/// The message's number.
pub const message_id = 0x04C5

/// The body of message 0x04C5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildRanks {
  GuildRanks(
    realm_id: Int,
    guild_id: Int,
    rank_1: GuildRank,
    rank_2: GuildRank,
    rank_3: GuildRank,
    rank_4: GuildRank,
    rank_5: GuildRank,
    rank_6: GuildRank,
    rank_7: GuildRank,
    rank_8: GuildRank,
    rank_9: GuildRank,
    rank_10: GuildRank,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildRanks) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> guild_rank.write(message.rank_1)
  |> guild_rank.write(message.rank_2)
  |> guild_rank.write(message.rank_3)
  |> guild_rank.write(message.rank_4)
  |> guild_rank.write(message.rank_5)
  |> guild_rank.write(message.rank_6)
  |> guild_rank.write(message.rank_7)
  |> guild_rank.write(message.rank_8)
  |> guild_rank.write(message.rank_9)
  |> guild_rank.write(message.rank_10)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildRanks, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(rank_1, reader) <- result.try(guild_rank.read(reader))
  use #(rank_2, reader) <- result.try(guild_rank.read(reader))
  use #(rank_3, reader) <- result.try(guild_rank.read(reader))
  use #(rank_4, reader) <- result.try(guild_rank.read(reader))
  use #(rank_5, reader) <- result.try(guild_rank.read(reader))
  use #(rank_6, reader) <- result.try(guild_rank.read(reader))
  use #(rank_7, reader) <- result.try(guild_rank.read(reader))
  use #(rank_8, reader) <- result.try(guild_rank.read(reader))
  use #(rank_9, reader) <- result.try(guild_rank.read(reader))
  use #(rank_10, reader) <- result.try(guild_rank.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildRanks(
    realm_id:,
    guild_id:,
    rank_1:,
    rank_2:,
    rank_3:,
    rank_4:,
    rank_5:,
    rank_6:,
    rank_7:,
    rank_8:,
    rank_9:,
    rank_10:,
  ))
}
