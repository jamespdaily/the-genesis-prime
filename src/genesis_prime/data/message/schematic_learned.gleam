//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x085F (schematic_learned), server to client: a crafting recipe the
//// character has learned: the client looks the recipe up in
//// TradeskillSchematic2, does nothing when it has no row, and otherwise adds
//// the recipe to the tradeskill's discovered list and to the learned list
//// (with no check for a recipe it holds, so a second message doubles the
//// entry), and for a recipe whose output item has a row writes the chat line
//// "Learned schematic" and raises CraftingSchematicLearned. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x85f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x085F

/// The body of message 0x085F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type SchematicLearned {
  SchematicLearned(
    tradeskill_id: Int,
    tradeskill_schematic2_id: Int,
    /// Open: What does the client use the two floats of a recipe an item taught
    /// for? It stores them beside the recipe in the tradeskill's discovered
    /// list (0x1403b6760 at +0x58) and no reader of them was traced. The server
    /// writes the TradeskillSchematic2 row's vectorX: the client's Lua
    /// documentation of a schematic names vectorX and vectorY the schematic's
    /// position on the crafting map, only useful for a variant, and the table
    /// holds non-zero values on exactly the 507 rows with
    /// tradeskillSchematic2IdParent not 0 and 0.0 on every base row; the use of
    /// the value by the client is not read.
    field_3: Int,
    /// Open: What does the client use the second float of a recipe an item
    /// taught for? Stored with the first (see field_3); the server writes the
    /// row's vectorY; no reader of it was traced.
    field_4: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: SchematicLearned) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("tradeskill_id", message.tradeskill_id, 32)
  |> bit_stream.write_unsigned(
    "tradeskill_schematic2_id",
    message.tradeskill_schematic2_id,
    32,
  )
  |> bit_stream.write_float32_bits("field_3", message.field_3)
  |> bit_stream.write_float32_bits("field_4", message.field_4)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(SchematicLearned, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(tradeskill_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(tradeskill_schematic2_id, reader) <- result.try(
    bit_stream.read_unsigned(reader, 32),
  )
  use #(field_3, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(field_4, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(SchematicLearned(
    tradeskill_id:,
    tradeskill_schematic2_id:,
    field_3:,
    field_4:,
  ))
}
