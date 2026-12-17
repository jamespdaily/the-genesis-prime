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
import gleam/result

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

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildOperationRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("field_3", message.field_3, 32)
  |> bit_stream.write_unsigned("field_4", message.field_4, 64)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_unsigned(
    "operation",
    guild_operation.to_value(message.operation),
    6,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildOperationRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(field_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(operation, reader) <- result.try(bit_stream.read_unsigned(reader, 6))
  let operation = guild_operation.from_value(operation)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildOperationRequest(
    realm_id:,
    guild_id:,
    field_3:,
    field_4:,
    name:,
    operation:,
  ))
}
