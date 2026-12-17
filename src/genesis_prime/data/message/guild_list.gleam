//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0497 (guild_list), server to client: the guilds the player is in
//// at world entry: a count, a 32-bit value, then that many guild data, then
//// that many member records of the player, then that many bank states. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x497` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_bank_state.{type GuildBankState}
import genesis_prime/data/message/guild_data.{type GuildData}
import genesis_prime/data/message/guild_member.{type GuildMember}

/// The message's number.
pub const message_id = 0x0497

/// The body of message 0x0497, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildList {
  GuildList(
    /// Open: What does the 32-bit value after the count mean? The reader reads
    /// it and the handler's use was not traced (opcode.0x497).
    field_2: Int,
    guilds: List(GuildData),
    members: List(GuildMember),
    bank_states: List(GuildBankState),
  )
}

/// A stub: no codec yet.
pub fn encode(message: GuildList) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildList, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
