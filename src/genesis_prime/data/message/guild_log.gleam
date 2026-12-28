//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0489 (guild_log), server to client: a guild log: the guild's
//// identity, whether it is the bank's log or the event log, and its lines. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x489` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_log_entry.{type GuildLogEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x0489

/// The body of message 0x0489, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildLog {
  GuildLog(
    realm_id: Int,
    guild_id: Int,
    bank_log: Int,
    entries: List(GuildLogEntry),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildLog) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("bank_log", message.bank_log, 1)
  |> bit_stream.write_array(
    "entries",
    message.entries,
    32,
    guild_log_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildLog, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(bank_log, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    guild_log_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildLog(realm_id:, guild_id:, bank_log:, entries:))
}
