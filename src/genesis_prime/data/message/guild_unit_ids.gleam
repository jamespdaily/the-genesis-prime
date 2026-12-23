//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04D4 (guild_unit_ids), server to client: the guilds a unit in
//// view belongs to: the unit id and the ids of its guilds, which replace the
//// whole list the client keeps for the unit; an empty list clears it. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x4d4` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x04D4

/// The body of message 0x04D4, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildUnitIds {
  GuildUnitIds(unit_id: Int, guild_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildUnitIds) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned_array("guild_ids", message.guild_ids, 8, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildUnitIds, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(guild_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    8,
    64,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildUnitIds(unit_id:, guild_ids:))
}
