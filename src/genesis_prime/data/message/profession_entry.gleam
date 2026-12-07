//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one tradeskill's record as 0x0856 and
//// 0x0860 carry it (the client reads both with 0x1400a3850): the tradeskill
//// id, the experience, the active word (bit 0 is the flag), two more 32-bit
//// words and 40 raw bytes; the client keeps the last three after the active
//// word with the entry and the server writes 0 in each. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x856` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type ProfessionEntry {
  ProfessionEntry(
    tradeskill_id: Int,
    experience: Int,
    active: Int,
    /// Open: What is the record's fourth 32-bit word for in the client (a
    /// talent screen, a tier display)? The reader 0x1400a3850 reads it and
    /// 0x1405e52f0 stores it with the entry; no use of it was traced, and
    /// whether a 0 hides or refuses a learned entry is not known. The server
    /// writes 0.
    field_4: Int,
    /// Open: What is the record's fifth 32-bit word for in the client? Read and
    /// stored with the fourth (see field_4); no use of it was traced. The
    /// server writes 0.
    field_5: Int,
    /// Open: What are the record's last 40 bytes (ten 32-bit words) for in the
    /// client? The reader takes them raw and 0x1405e52f0 stores them after the
    /// fifth word; no use of them was traced. The server writes 0 in every
    /// byte.
    field_6: BitArray,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: ProfessionEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("tradeskill_id", record.tradeskill_id, 32)
  |> bit_stream.write_unsigned("experience", record.experience, 32)
  |> bit_stream.write_unsigned("active", record.active, 32)
  |> bit_stream.write_unsigned("field_4", record.field_4, 32)
  |> bit_stream.write_unsigned("field_5", record.field_5, 32)
  |> bit_stream.write_raw_bytes("field_6", record.field_6, 40)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(ProfessionEntry, Reader), DecodeError) {
  use #(tradeskill_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(experience, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(active, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_5, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_6, reader) <- result.try(bit_stream.read_raw_bytes(reader, 40))
  Ok(#(
    ProfessionEntry(
      tradeskill_id:,
      experience:,
      active:,
      field_4:,
      field_5:,
      field_6:,
    ),
    reader,
  ))
}
