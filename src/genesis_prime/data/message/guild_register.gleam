//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0481 (guild_register), client to server: the client asks to
//// register a guild at a registrar: the unit id of the registrar (the client
//// sends 0 unless the player's interaction is with a creature of kind 0x46),
//// the guild type, the guild name and the master, council and member rank
//// names in the order GuildLib.Create passes them, the standard (all parts 0
//// from the Lua call) and one flag the Lua call passes as 0. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x481` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_standard.{type GuildStandard}

/// The message's number.
pub const message_id = 0x0481

/// The body of message 0x0481, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildRegister {
  GuildRegister(
    unit_id: Int,
    guild_type: Int,
    name: String,
    master_rank_name: String,
    council_rank_name: String,
    member_rank_name: String,
    standard: GuildStandard,
    /// Open: What does the 1-bit flag mean? GuildLib.Create passes 0 and no use
    /// was traced (opcode.0x481).
    field_8: Int,
  )
}

/// A stub: no codec yet.
pub fn encode(message: GuildRegister) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildRegister, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
