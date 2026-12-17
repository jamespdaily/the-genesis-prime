//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0481 (guild_register), client to server: the client asks to
//// register a guild at a registrar: the unit id of the registrar (the client
//// sends 0 unless the player's interaction is with a creature of kind 0x46),
//// the guild type, the guild name and the master, council and member rank
//// names in the order GuildLib.Create passes them, the standard (all parts 0
//// from the Lua call) and one flag the Lua call passes as 0. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x481` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import gleam/result

/// The message's number.
pub const message_id = 0x0481

/// The body of message 0x0481, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildRegister {
  GuildRegister(
    unit_id: Int,
    guild_type: Int,
    name: String,
    master_rank_name: String,
    council_rank_name: String,
    member_rank_name: String,
    standard: GuildStandard,
    /// Open: What does the 1-bit flag mean? GuildLib.Create passes 0 and no use
    /// was traced (opcode.0x481).
    field_8: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildRegister) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("guild_type", message.guild_type, 4)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_wide_text("master_rank_name", message.master_rank_name)
  |> bit_stream.write_wide_text("council_rank_name", message.council_rank_name)
  |> bit_stream.write_wide_text("member_rank_name", message.member_rank_name)
  |> guild_standard.write(message.standard)
  |> bit_stream.write_unsigned("field_8", message.field_8, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildRegister, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(guild_type, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(master_rank_name, reader) <- result.try(bit_stream.read_wide_text(
    reader,
  ))
  use #(council_rank_name, reader) <- result.try(bit_stream.read_wide_text(
    reader,
  ))
  use #(member_rank_name, reader) <- result.try(bit_stream.read_wide_text(
    reader,
  ))
  use #(standard, reader) <- result.try(guild_standard.read(reader))
  use #(field_8, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildRegister(
    unit_id:,
    guild_type:,
    name:,
    master_rank_name:,
    council_rank_name:,
    member_rank_name:,
    standard:,
    field_8:,
  ))
}
