//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one line of a guild's log: its id, its type
//// (1000 money put in, 1001 money taken out), 32 bytes that the type gives a
//// meaning, and its age in days, below 0 for the past. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `0x140091140` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildLogEntry {
  GuildLogEntry(entry_id: Int, entry_type: Int, data: BitArray, age_days: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GuildLogEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("entry_id", record.entry_id, 64)
  |> bit_stream.write_unsigned("entry_type", record.entry_type, 17)
  |> bit_stream.write_raw_bytes("data", record.data, 32)
  |> bit_stream.write_float32_bits("age_days", record.age_days)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GuildLogEntry, Reader), DecodeError) {
  use #(entry_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(entry_type, reader) <- result.try(bit_stream.read_unsigned(reader, 17))
  use #(data, reader) <- result.try(bit_stream.read_raw_bytes(reader, 32))
  use #(age_days, reader) <- result.try(bit_stream.read_float32_bits(reader))
  Ok(#(GuildLogEntry(entry_id:, entry_type:, data:, age_days:), reader))
}
