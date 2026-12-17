//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04AE (guild_unit_name), server to client: the guild name of a
//// unit in view: the unit id, the guild's name and the guild type; the client
//// sets the name its nameplate shows. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x4ae` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x04AE

/// The body of message 0x04AE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildUnitName {
  GuildUnitName(unit_id: Int, guild_name: String, guild_type: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildUnitName) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_wide_text("guild_name", message.guild_name)
  |> bit_stream.write_unsigned("guild_type", message.guild_type, 4)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildUnitName, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(guild_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(guild_type, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildUnitName(unit_id:, guild_name:, guild_type:))
}
