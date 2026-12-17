//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0491 (guild_invite), server to client: a guild invites the
//// player: the guild's name, the inviter's name, the flags, the guild type and
//// a 64-bit value the invite's spam report is filed under; the handler raises
//// GuildInvite and keeps the invite until the player answers with 0x490. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x491` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0491

/// The body of message 0x0491, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildInvite {
  GuildInvite(
    guild_name: String,
    inviter_name: String,
    flags: Int,
    guild_type: Int,
    /// Open: Does the 64-bit value hold the inviter's id or the guild's id? The
    /// client stores it as the id of the invite-spam report that
    /// GuildLib.PrepareInfractionReportInvite builds, and with 0 that call
    /// returns nothing, so the report button of the invite fails; which id the
    /// report needs is not read (opcode.0x491).
    field_5: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildInvite) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("guild_name", message.guild_name)
  |> bit_stream.write_wide_text("inviter_name", message.inviter_name)
  |> bit_stream.write_unsigned("flags", message.flags, 32)
  |> bit_stream.write_unsigned("guild_type", message.guild_type, 4)
  |> bit_stream.write_unsigned("field_5", message.field_5, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildInvite, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(guild_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(inviter_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(guild_type, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(field_5, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildInvite(guild_name:, inviter_name:, flags:, guild_type:, field_5:))
}
