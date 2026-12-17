//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04A2 (guild_member_removed), server to client: a member leaves a
//// guild: the guild's identity, the removed member's identity and the guild's
//// new member and online counts. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x4a2` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x04A2

/// The body of message 0x04A2, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildMemberRemoved {
  GuildMemberRemoved(
    realm_id: Int,
    guild_id: Int,
    removed_realm_id: Int,
    removed_character_id: Int,
    member_count: Int,
    online_count: Int,
  )
}

/// A stub: no codec yet.
pub fn encode(message: GuildMemberRemoved) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildMemberRemoved, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
