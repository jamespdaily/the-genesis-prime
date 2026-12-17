//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0491 (guild_invite), server to client: a guild invites the
//// player: the guild's name, the inviter's name, the flags, the guild type and
//// a 64-bit value; the handler raises GuildInvite and keeps the invite until
//// the player answers with 0x490. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x491` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0491

/// The body of message 0x0491, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildInvite {
  GuildInvite(
    guild_name: String,
    inviter_name: String,
    flags: Int,
    guild_type: Int,
    /// Open: What does the 64-bit value mean? The client stores it as the
    /// invite's sixth value, probably the guild's id, and no use was traced
    /// (opcode.0x491).
    field_5: Int,
  )
}

/// A stub: no codec yet.
pub fn encode(message: GuildInvite) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildInvite, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
