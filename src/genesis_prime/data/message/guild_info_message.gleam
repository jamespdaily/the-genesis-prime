//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x048F (guild_info_message), server to client: a guild's new info
//// text: the guild's identity and the text; the client stores it and raises
//// GuildInfoMessage. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x48f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x048F

/// The body of message 0x048F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildInfoMessage {
  GuildInfoMessage(realm_id: Int, guild_id: Int, text: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildInfoMessage) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_wide_text("text", message.text)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildInfoMessage, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(text, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildInfoMessage(realm_id:, guild_id:, text:))
}
