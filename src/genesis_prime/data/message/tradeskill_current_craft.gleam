//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0854 (tradeskill_current_craft), server to client: the player's
//// current craft, which replaces every value the client holds of it: the
//// recipe (0 for none), the circuit words, the counts, the catalysts, where
//// the marker lies on the grid and the three multipliers. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x854` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0854

/// The body of message 0x0854, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillCurrentCraft {
  TradeskillCurrentCraft(
    schematic_id: Int,
    circuit_stat_word: Int,
    circuit_rune_word: Int,
    craft_count: Int,
    additive_count: Int,
    catalyst_count: Int,
    catalyst_item2_id_1: Int,
    catalyst_item2_id_2: Int,
    catalyst_item2_id_3: Int,
    catalyst_item2_id_4: Int,
    catalyst_item2_id_5: Int,
    global_catalyst_item2_id: Int,
    marker_x: Int,
    marker_y: Int,
    radius_multiplier: Int,
    /// Open: What is the fourth float for? No saved code of the client reads it
    /// (opcode.0x854.multipliers); the server writes 1.0.
    /// Safe by `opcode.0x854.multipliers`: the client's code gives this field
    /// no use the server needs, and that fact shows its value is safe.
    unread_multiplier: Int,
    discovery_radius_multiplier: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: TradeskillCurrentCraft,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("schematic_id", message.schematic_id, 15)
  |> bit_stream.write_unsigned(
    "circuit_stat_word",
    message.circuit_stat_word,
    64,
  )
  |> bit_stream.write_unsigned(
    "circuit_rune_word",
    message.circuit_rune_word,
    32,
  )
  |> bit_stream.write_unsigned("craft_count", message.craft_count, 32)
  |> bit_stream.write_unsigned("additive_count", message.additive_count, 32)
  |> bit_stream.write_unsigned("catalyst_count", message.catalyst_count, 32)
  |> bit_stream.write_unsigned(
    "catalyst_item2_id_1",
    message.catalyst_item2_id_1,
    32,
  )
  |> bit_stream.write_unsigned(
    "catalyst_item2_id_2",
    message.catalyst_item2_id_2,
    32,
  )
  |> bit_stream.write_unsigned(
    "catalyst_item2_id_3",
    message.catalyst_item2_id_3,
    32,
  )
  |> bit_stream.write_unsigned(
    "catalyst_item2_id_4",
    message.catalyst_item2_id_4,
    32,
  )
  |> bit_stream.write_unsigned(
    "catalyst_item2_id_5",
    message.catalyst_item2_id_5,
    32,
  )
  |> bit_stream.write_unsigned(
    "global_catalyst_item2_id",
    message.global_catalyst_item2_id,
    18,
  )
  |> bit_stream.write_float32_bits("marker_x", message.marker_x)
  |> bit_stream.write_float32_bits("marker_y", message.marker_y)
  |> bit_stream.write_float32_bits(
    "radius_multiplier",
    message.radius_multiplier,
  )
  |> bit_stream.write_float32_bits(
    "unread_multiplier",
    message.unread_multiplier,
  )
  |> bit_stream.write_float32_bits(
    "discovery_radius_multiplier",
    message.discovery_radius_multiplier,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillCurrentCraft, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(schematic_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(circuit_stat_word, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(circuit_rune_word, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(craft_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(additive_count, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(catalyst_count, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(catalyst_item2_id_1, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(catalyst_item2_id_2, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(catalyst_item2_id_3, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(catalyst_item2_id_4, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(catalyst_item2_id_5, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(global_catalyst_item2_id, reader) <- result.try(
    bit_stream.read_unsigned(reader, 18),
  )
  use #(marker_x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(marker_y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(radius_multiplier, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(unread_multiplier, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(discovery_radius_multiplier, reader) <- result.try(
    bit_stream.read_float32_bits(reader),
  )
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillCurrentCraft(
    schematic_id:,
    circuit_stat_word:,
    circuit_rune_word:,
    craft_count:,
    additive_count:,
    catalyst_count:,
    catalyst_item2_id_1:,
    catalyst_item2_id_2:,
    catalyst_item2_id_3:,
    catalyst_item2_id_4:,
    catalyst_item2_id_5:,
    global_catalyst_item2_id:,
    marker_x:,
    marker_y:,
    radius_multiplier:,
    unread_multiplier:,
    discovery_radius_multiplier:,
  ))
}
