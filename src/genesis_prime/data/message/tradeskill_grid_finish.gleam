//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0850 (tradeskill_grid_finish), client to server: the player
//// finishes the current grid craft: the client has started its own cast of the
//// craft spell and names its id for the cast, the station unit id and the
//// TradeskillSchematic2 id. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x850` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0850

/// The body of message 0x0850, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillGridFinish {
  TradeskillGridFinish(
    client_cast_id: Int,
    station_unit_id: Int,
    schematic_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillGridFinish) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 31)
  |> bit_stream.write_unsigned("station_unit_id", message.station_unit_id, 32)
  |> bit_stream.write_unsigned("schematic_id", message.schematic_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillGridFinish, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(client_cast_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    31,
  ))
  use #(station_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(schematic_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillGridFinish(client_cast_id:, station_unit_id:, schematic_id:))
}
