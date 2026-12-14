//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one entry of message 0x07CA: its own id
//// (the client uses it only to refuse a second entry with the same id in the
//// same content's list of the same kind), the RewardRotationContent id it
//// belongs to (an id with no row drops the entry whole), the days it lasts
//// from now (the client turns them into the end time, and into the content
//// type's expiry), the list kind (1 a RewardRotationItem row, 2 a
//// RewardRotationEssence row, 3 a RewardRotationModifier row; any other is not
//// filed) and the row id of the kind's table. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `0x1400a1e20`
//// names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type RewardRotationEntry {
  RewardRotationEntry(
    entry_id: Int,
    content_id: Int,
    days: Int,
    kind: Int,
    row_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: RewardRotationEntry,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("entry_id", record.entry_id, 32)
  |> bit_stream.write_unsigned("content_id", record.content_id, 14)
  |> bit_stream.write_float32_bits("days", record.days)
  |> bit_stream.write_unsigned("kind", record.kind, 8)
  |> bit_stream.write_unsigned("row_id", record.row_id, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(RewardRotationEntry, Reader), DecodeError) {
  use #(entry_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(content_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(days, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(kind, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(row_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    RewardRotationEntry(entry_id:, content_id:, days:, kind:, row_id:),
    reader,
  ))
}
