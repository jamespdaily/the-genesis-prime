//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one owned title of the 0x018B list: the
//// title's id, whether it is revoked, whether it is scheduled and 32 bits of
//// remaining time; the client keeps them with the entry, and what the
//// scheduled bit and the remaining time do is not traced, because no step uses
//// them yet (opcode.0x18b). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x18b` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type OwnedTitleEntry {
  OwnedTitleEntry(
    title_id: Int,
    revoked: Int,
    /// Open: What does the client do with the scheduled bit? The reader keeps
    /// it with the entry and no use of it was traced (opcode.0x18b).
    scheduled: Int,
    /// Open: What does the client do with the 32 bits of remaining time, and in
    /// which unit are they counted? The reader keeps them with the entry and no
    /// use of them was traced (opcode.0x18b).
    remaining_time: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: OwnedTitleEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("title_id", record.title_id, 14)
  |> bit_stream.write_unsigned("revoked", record.revoked, 1)
  |> bit_stream.write_unsigned("scheduled", record.scheduled, 1)
  |> bit_stream.write_unsigned("remaining_time", record.remaining_time, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(OwnedTitleEntry, Reader), DecodeError) {
  use #(title_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(revoked, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(scheduled, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(remaining_time, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  Ok(#(
    OwnedTitleEntry(title_id:, revoked:, scheduled:, remaining_time:),
    reader,
  ))
}
