//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04AE (guild_unit_name), server to client: the guild name of a
//// unit in view: the unit id, the guild's name and the guild type; the client
//// sets the name its nameplate shows. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x4ae` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x04AE

/// The body of message 0x04AE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildUnitName {
  GuildUnitName(unit_id: Int, guild_name: String, guild_type: Int)
}

/// A stub: no codec yet.
pub fn encode(message: GuildUnitName) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildUnitName, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
