//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one raid marker: the marker id and the id
//// of the unit it is set on; the client raises Group_SetMark with them. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `0x140080710` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupMark {
  GroupMark(marker_id: Int, unit_id: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GroupMark) -> Writer {
  writer
  |> bit_stream.write_unsigned("marker_id", record.marker_id, 32)
  |> bit_stream.write_unsigned("unit_id", record.unit_id, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GroupMark, Reader), DecodeError) {
  use #(marker_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(GroupMark(marker_id:, unit_id:), reader))
}
