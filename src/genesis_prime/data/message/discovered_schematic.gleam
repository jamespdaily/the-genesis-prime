//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one discovered recipe of the login list
//// 0x0856: a TradeskillSchematic2 id and two floats (read by 0x140081df0); the
//// server sends none. Its fields are listed in `schema.toml` with the client's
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
    /// Open: What is the entry's first float for in the client? The reader
    /// 0x140081df0 reads it; 0x085F stores the row's vectorX in the same place
    /// and no reader of it was traced. The server sends no entry
    /// (opcode.0x856).
    /// Safe by `opcode.0x856`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_2: Int,
    /// Open: What is the entry's second float for in the client? Read and
    /// stored with the first (see field_2), no reader traced; 0x085F stores the
    /// row's vectorY there. The server sends no entry (opcode.0x856).
    /// Safe by `opcode.0x856`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_3: Int,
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
  |> bit_stream.write_float32_bits("field_2", record.field_2)
  |> bit_stream.write_float32_bits("field_3", record.field_3)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(DiscoveredSchematic, Reader), DecodeError) {
  use #(tradeskill_schematic2_id, reader) <- result.try(
    bit_stream.read_unsigned(reader, 32),
  )
  use #(field_2, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(field_3, reader) <- result.try(bit_stream.read_float32_bits(reader))
  Ok(#(
    DiscoveredSchematic(tradeskill_schematic2_id:, field_2:, field_3:),
    reader,
  ))
}
