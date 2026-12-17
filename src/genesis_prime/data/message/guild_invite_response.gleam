//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0490 (guild_invite_response), client to server: the client
//// answers a guild invite: one bit, 1 to accept and 0 to decline. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x490` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0490

/// The body of message 0x0490, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildInviteResponse {
  GuildInviteResponse(accepted: Int)
}

/// A stub: no codec yet.
pub fn encode(message: GuildInviteResponse) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildInviteResponse, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
