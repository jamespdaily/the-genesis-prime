//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04B1 (guild_operation_request), client to server: the client asks
//// for an operation on a guild: the guild's identity, a rank counted from 0, a
//// data value, a text and the operation; a field an operation does not use is
//// 0 or empty. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x4b1` names the message.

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
    rank: Int,
    data: Int,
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
  |> bit_stream.write_unsigned("rank", message.rank, 32)
  |> bit_stream.write_unsigned("data", message.data, 64)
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
  use #(rank, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(data, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(operation, reader) <- result.try(bit_stream.read_unsigned(reader, 6))
  let operation = guild_operation.from_value(operation)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildOperationRequest(
    realm_id:,
    guild_id:,
    rank:,
    data:,
    name:,
    operation:,
  ))
}
