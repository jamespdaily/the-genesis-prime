//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04AC (guild_nameplate_change), server to client: the guild's
//// nameplate flag: when the identity is the player's guild the client sets the
//// flag it keeps and raises GuildNameplateChange. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x4ac` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x04AC

/// The body of message 0x04AC, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildNameplateChange {
  GuildNameplateChange(realm_id: Int, guild_id: Int)
}

/// A stub: no codec yet.
pub fn encode(message: GuildNameplateChange) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildNameplateChange, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
