//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0493 (guild_joined), server to client: the data of one guild the
//// player is in: the guild's data, the player's own member record, the bank
//// state and the nameplate flag; the client adds the guild and raises
//// GuildChange. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x493` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_bank_state.{type GuildBankState}
import genesis_prime/data/message/guild_data.{type GuildData}
import genesis_prime/data/message/guild_member.{type GuildMember}

/// The message's number.
pub const message_id = 0x0493

/// The body of message 0x0493, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildJoined {
  GuildJoined(
    guild: GuildData,
    member: GuildMember,
    bank_state: GuildBankState,
    nameplate_flag: Int,
  )
}

/// A stub: no codec yet.
pub fn encode(message: GuildJoined) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildJoined, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
