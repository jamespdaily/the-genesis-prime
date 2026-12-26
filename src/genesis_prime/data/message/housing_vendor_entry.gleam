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
    unread_1: Int,
    plug_item_id: Int,
    unread_3: Int,
    unread_4: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: HousingVendorEntry,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("unread_1", record.unread_1, 64)
  |> bit_stream.write_unsigned("plug_item_id", record.plug_item_id, 32)
  |> bit_stream.write_unsigned("unread_3", record.unread_3, 32)
  |> bit_stream.write_unsigned("unread_4", record.unread_4, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(HousingVendorEntry, Reader), DecodeError) {
  use #(unread_1, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(plug_item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(unread_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(unread_4, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    HousingVendorEntry(unread_1:, plug_item_id:, unread_3:, unread_4:),
    reader,
  ))
}
