//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04B1 (guild_operation_request), client to server: the client asks
//// for an operation on a guild: the guild's identity, two values the senders
//// always set to 0, a name (read for kick and invite, empty otherwise) and the
//// operation: 1 disband, 8 invite, 9 kick, 10 leave, 11 request the roster.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x4b1` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_operation.{type GuildOperation}

/// The message's number.
pub const message_id = 0x04B1

/// The body of message 0x04B1, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildOperationRequest {
  GuildOperationRequest(
    realm_id: Int,
    guild_id: Int,
    /// Open: What does the 32-bit value mean? Every sender sets it to 0
    /// (opcode.0x4b1).
    field_3: Int,
    /// Open: What does the 64-bit value mean? Every sender sets it to 0
    /// (opcode.0x4b1).
    field_4: Int,
    name: String,
    operation: GuildOperation,
  )
}

/// A stub: no codec yet.
pub fn encode(message: GuildOperationRequest) -> Result(BitArray, EncodeError) {
  let _ = message
  Error(bit_stream.ValueDoesNotFit("stub", 0, 0))
}

/// A stub: no codec yet.
pub fn decode(body: BitArray) -> Result(GuildOperationRequest, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
