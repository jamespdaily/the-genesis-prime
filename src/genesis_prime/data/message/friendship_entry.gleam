//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one entry of the friendship list; the
//// server sends none, so no value of it is written. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3be` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type FriendshipEntry {
  FriendshipEntry(
    /// Open: What is the entry's first 64-bit value? The reader 0x14009bd70
    /// reads it and the list handler 0x1405dfab0 keys the entry on it; no Lua
    /// name was traced. The server sends no entry (opcode.0x3be).
    /// Safe by `opcode.0x3be`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_1: Int,
    /// Open: What is the entry's 14-bit value? Read and stored with no use
    /// traced. The server sends no entry (opcode.0x3be).
    /// Safe by `opcode.0x3be`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_2: Int,
    /// Open: What is the entry's second 64-bit value? Read and stored with no
    /// use traced. The server sends no entry (opcode.0x3be).
    /// Safe by `opcode.0x3be`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_3: Int,
    /// Open: What is the entry's text? Read and stored with no use traced. The
    /// server sends no entry (opcode.0x3be).
    /// Safe by `opcode.0x3be`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_4: String,
    /// Open: What is the entry's 4-bit value (the friendship type of 0x3b4 is
    /// also 4 bits)? Read and stored with no use traced. The server sends no
    /// entry (opcode.0x3be).
    /// Safe by `opcode.0x3be`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_5: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: FriendshipEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("field_1", record.field_1, 64)
  |> bit_stream.write_unsigned("field_2", record.field_2, 14)
  |> bit_stream.write_unsigned("field_3", record.field_3, 64)
  |> bit_stream.write_wide_text("field_4", record.field_4)
  |> bit_stream.write_unsigned("field_5", record.field_5, 4)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(FriendshipEntry, Reader), DecodeError) {
  use #(field_1, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(field_2, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(field_3, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(field_4, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(field_5, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  Ok(#(
    FriendshipEntry(field_1:, field_2:, field_3:, field_4:, field_5:),
    reader,
  ))
}
