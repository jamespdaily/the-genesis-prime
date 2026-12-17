//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04CA (guild_result_notice_second), server to client: a second
//// message that shares the reader and handler of 0x4c9 (same fields, same
//// event); what makes the client's server send this id rather than 0x4c9 was
//// not traced. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x4ca` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_result.{type GuildResult}

/// The message's number.
pub const message_id = 0x04CA

/// The body of message 0x04CA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildResultNoticeSecond {
  GuildResultNoticeSecond(
    realm_id: Int,
    guild_id: Int,
    rank_index: Int,
    name: String,
    result: GuildResult,
  )
}

/// A stub: no codec yet.
pub fn encode(message: GuildResultNoticeSecond) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildResultNoticeSecond, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
