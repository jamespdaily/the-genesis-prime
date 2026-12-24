//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0851 (tradeskill_grid_craft), client to server: the player starts
//// a craft of a recipe that uses the grid: the cast id 0, as no cast starts,
//// the station unit id, the TradeskillSchematic2 id, the count and a
//// catalyst's Item2 id, 0 for none. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x851` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0851

/// The body of message 0x0851, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillGridCraft {
  TradeskillGridCraft(
    client_cast_id: Int,
    station_unit_id: Int,
    schematic_id: Int,
    count: Int,
    catalyst_item2_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillGridCraft) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 32)
  |> bit_stream.write_unsigned("station_unit_id", message.station_unit_id, 32)
  |> bit_stream.write_unsigned("schematic_id", message.schematic_id, 32)
  |> bit_stream.write_unsigned("count", message.count, 32)
  |> bit_stream.write_unsigned(
    "catalyst_item2_id",
    message.catalyst_item2_id,
    18,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillGridCraft, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(client_cast_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(station_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(schematic_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(catalyst_item2_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillGridCraft(
    client_cast_id:,
    station_unit_id:,
    schematic_id:,
    count:,
    catalyst_item2_id:,
  ))
}
