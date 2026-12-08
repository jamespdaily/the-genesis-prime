//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one achievement of the 0x00AE list, as the
//// entry reader 0x14008c450 reads it: the Achievement id (15 bits), two 32-bit
//// words (a counter's progress, or the checklist bits 0 to 31 and 32 to 63)
//// and the completion time as a Windows FILETIME (0 means not complete). Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0xae` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AchievementEntry {
  AchievementEntry(
    achievement_id: Int,
    word_a: Int,
    word_b: Int,
    completed_filetime: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: AchievementEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("achievement_id", record.achievement_id, 15)
  |> bit_stream.write_unsigned("word_a", record.word_a, 32)
  |> bit_stream.write_unsigned("word_b", record.word_b, 32)
  |> bit_stream.write_unsigned(
    "completed_filetime",
    record.completed_filetime,
    64,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AchievementEntry, Reader), DecodeError) {
  use #(achievement_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    15,
  ))
  use #(word_a, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(word_b, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(completed_filetime, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  Ok(#(
    AchievementEntry(achievement_id:, word_a:, word_b:, completed_filetime:),
    reader,
  ))
}
