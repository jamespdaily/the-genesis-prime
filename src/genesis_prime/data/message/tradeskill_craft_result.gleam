//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0853 (tradeskill_craft_result), server to client: the end of a
//// craft: whether it passed, the recipe, the item made, the experience earned
//// and the materials returned; the handler clears the craft the client keeps
//// pending, so every craft the client began ends with one, and a craft that
//// ended without its go carries pass 0, item 0, experience 0 and no materials.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x853` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0853

/// The body of message 0x0853, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillCraftResult {
  TradeskillCraftResult(
    pass: Int,
    schematic_id: Int,
    item2_id: Int,
    /// Open: What is the reader's fourth value for? The reader 0x1400a4560
    /// reads it and no use of it was traced; the server writes 0.
    /// Safe by `opcode.0x853`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_4: Int,
    hot_or_cold: Int,
    direction: Int,
    experience: Int,
    returned_materials: List(Int),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillCraftResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("pass", message.pass, 1)
  |> bit_stream.write_unsigned("schematic_id", message.schematic_id, 15)
  |> bit_stream.write_unsigned("item2_id", message.item2_id, 18)
  |> bit_stream.write_unsigned("field_4", message.field_4, 32)
  |> bit_stream.write_unsigned("hot_or_cold", message.hot_or_cold, 32)
  |> bit_stream.write_unsigned("direction", message.direction, 4)
  |> bit_stream.write_unsigned("experience", message.experience, 32)
  |> bit_stream.write_unsigned_array(
    "returned_materials",
    message.returned_materials,
    32,
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillCraftResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(pass, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(schematic_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(item2_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(hot_or_cold, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(direction, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(experience, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(returned_materials, reader) <- result.try(
    bit_stream.read_unsigned_array(reader, 32, 32),
  )
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillCraftResult(
    pass:,
    schematic_id:,
    item2_id:,
    field_4:,
    hot_or_cold:,
    direction:,
    experience:,
    returned_materials:,
  ))
}
