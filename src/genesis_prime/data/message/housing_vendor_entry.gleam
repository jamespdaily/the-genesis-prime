//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one entry of a vendor list, 64, 32, 32 and
//// 32 bits; of a plug list the client reads only the second value, the
//// HousingPlugItem id (opcode.0x508). Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x508` names the
//// record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type HousingVendorEntry {
  HousingVendorEntry(
    /// Open: What is the 64-bit value of a vendor list entry? No reader of it
    /// was found in the plug list's two readers (opcode.0x508).
    field_1: Int,
    plug_item_id: Int,
    /// Open: What is the second value after the plug id of a vendor list entry?
    /// No reader of it was found (opcode.0x508).
    field_3: Int,
    /// Open: What is the last value of a vendor list entry? No reader of it was
    /// found (opcode.0x508).
    field_4: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: HousingVendorEntry,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("field_1", record.field_1, 64)
  |> bit_stream.write_unsigned("plug_item_id", record.plug_item_id, 32)
  |> bit_stream.write_unsigned("field_3", record.field_3, 32)
  |> bit_stream.write_unsigned("field_4", record.field_4, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(HousingVendorEntry, Reader), DecodeError) {
  use #(field_1, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(plug_item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(HousingVendorEntry(field_1:, plug_item_id:, field_3:, field_4:), reader))
}
