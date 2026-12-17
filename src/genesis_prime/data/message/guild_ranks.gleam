//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04C5 (guild_ranks), server to client: the ten rank slots of a
//// guild: its identity and ten ranks; the client replaces the guild's ranks
//// and raises GuildChange. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x4c5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_rank.{type GuildRank}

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

/// A stub: no codec yet.
pub fn encode(message: GuildRanks) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildRanks, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
