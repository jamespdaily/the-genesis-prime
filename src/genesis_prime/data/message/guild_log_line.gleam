//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0487 (guild_log_line), server to client: one line is added to a
//// guild's news list. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x487` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_log_entry.{type GuildLogEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x0487

/// The body of message 0x0487, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildLogLine {
  GuildLogLine(realm_id: Int, guild_id: Int, entry: GuildLogEntry)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildLogLine) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> guild_log_entry.write(message.entry)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildLogLine, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(entry, reader) <- result.try(guild_log_entry.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildLogLine(realm_id:, guild_id:, entry:))
}
