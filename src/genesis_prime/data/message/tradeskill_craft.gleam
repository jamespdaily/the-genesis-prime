//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0852 (tradeskill_craft), client to server: the client pressed
//// Craft for a plain recipe at a station and started its own cast of the craft
//// spell (GameFormula 417, Spell4 70386): its own id for the cast (0 for a
//// circuit craft, which starts no cast), the station's unit id, the
//// TradeskillSchematic2 id and the count; the client waits for the server's
//// start of the cast (0x7FD) under that id and for the result (0x853) after
//// it. Its fields are listed in `schema.toml` with the client's evidence, and
//// the fact file's `opcode.0x852` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0852

/// The body of message 0x0852, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillCraft {
  TradeskillCraft(
    client_cast_id: Int,
    station_unit_id: Int,
    schematic_id: Int,
    count: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillCraft) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 32)
  |> bit_stream.write_unsigned("station_unit_id", message.station_unit_id, 32)
  |> bit_stream.write_unsigned("schematic_id", message.schematic_id, 32)
  |> bit_stream.write_unsigned("count", message.count, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillCraft, DecodeError) {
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
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillCraft(client_cast_id:, station_unit_id:, schematic_id:, count:))
}
