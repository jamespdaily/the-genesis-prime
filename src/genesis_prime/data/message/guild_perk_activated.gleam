//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04B6 (guild_perk_activated), server to client: a guild's perk is
//// active for the days given: the client shows the time left until 0x4ba. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x4b6` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x04B6

/// The body of message 0x04B6, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildPerkActivated {
  GuildPerkActivated(realm_id: Int, guild_id: Int, perk_id: Int, days_left: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildPerkActivated) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("perk_id", message.perk_id, 14)
  |> bit_stream.write_float32_bits("days_left", message.days_left)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildPerkActivated, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(perk_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(days_left, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildPerkActivated(realm_id:, guild_id:, perk_id:, days_left:))
}
