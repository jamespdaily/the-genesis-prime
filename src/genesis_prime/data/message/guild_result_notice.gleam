//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04C9 (guild_result_notice), server to client: the result of a
//// guild action: the guild's identity, a rank (the event gets it plus 1), a
//// name and the result; the handler raises the UI event GuildResult. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x4c9` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_result.{type GuildResult}

/// The message's number.
pub const message_id = 0x04C9

/// The body of message 0x04C9, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildResultNotice {
  GuildResultNotice(
    realm_id: Int,
    guild_id: Int,
    rank_index: Int,
    name: String,
    result: GuildResult,
  )
}

/// A stub: no codec yet.
pub fn encode(message: GuildResultNotice) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildResultNotice, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
