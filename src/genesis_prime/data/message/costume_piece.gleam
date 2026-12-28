//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one piece of a saved costume: its Item2 id,
//// 0 for none, and three DyeColorRamp ids, 0 for no dye. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x255` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type CostumePiece {
  CostumePiece(item2_id: Int, dye_1: Int, dye_2: Int, dye_3: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: CostumePiece) -> Writer {
  writer
  |> bit_stream.write_unsigned("item2_id", record.item2_id, 18)
  |> bit_stream.write_unsigned("dye_1", record.dye_1, 32)
  |> bit_stream.write_unsigned("dye_2", record.dye_2, 32)
  |> bit_stream.write_unsigned("dye_3", record.dye_3, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(CostumePiece, Reader), DecodeError) {
  use #(item2_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(dye_1, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_2, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(CostumePiece(item2_id:, dye_1:, dye_2:, dye_3:), reader))
}
