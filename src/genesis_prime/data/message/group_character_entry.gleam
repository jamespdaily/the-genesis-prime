//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one extra entry of a group member's
//// details: a 15-bit value and a 16-bit value; what the client does with them
//// was not traced. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x1400ad150` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupCharacterEntry {
  GroupCharacterEntry(
    /// Open: What does the client keep this 15-bit value for? The reader keeps
    /// it and no use was traced.
    value_15: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// it and no use was traced.
    value_16: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: GroupCharacterEntry,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("value_15", record.value_15, 15)
  |> bit_stream.write_unsigned("value_16", record.value_16, 16)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(GroupCharacterEntry, Reader), DecodeError) {
  use #(value_15, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(value_16, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  Ok(#(GroupCharacterEntry(value_15:, value_16:), reader))
}
