//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one discovered recipe of the login list
//// 0x0856: a TradeskillSchematic2 id and the centre of its circle (read by
//// 0x140081df0). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x856` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type DiscoveredSchematic {
  DiscoveredSchematic(
    tradeskill_schematic2_id: Int,
    centre_x: Int,
    centre_y: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: DiscoveredSchematic,
) -> Writer {
  writer
  |> bit_stream.write_unsigned(
    "tradeskill_schematic2_id",
    record.tradeskill_schematic2_id,
    32,
  )
  |> bit_stream.write_float32_bits("centre_x", record.centre_x)
  |> bit_stream.write_float32_bits("centre_y", record.centre_y)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(DiscoveredSchematic, Reader), DecodeError) {
  use #(tradeskill_schematic2_id, reader) <- result.try(
    bit_stream.read_unsigned(reader, 32),
  )
  use #(centre_x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(centre_y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  Ok(#(
    DiscoveredSchematic(tradeskill_schematic2_id:, centre_x:, centre_y:),
    reader,
  ))
}
