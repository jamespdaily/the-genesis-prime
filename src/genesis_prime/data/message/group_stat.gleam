//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one of the five stat entries of a group
//// member: a 16-bit value and an 8-bit value, which the client keeps with the
//// member; what the client does with them was not traced. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `0x1400823c0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupStat {
  GroupStat(
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// it in the member and no use was traced.
    value_16: Int,
    /// Open: What does the client keep this 8-bit value for? The reader keeps
    /// it in the member and no use was traced.
    value_8: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GroupStat) -> Writer {
  writer
  |> bit_stream.write_unsigned("value_16", record.value_16, 16)
  |> bit_stream.write_unsigned("value_8", record.value_8, 8)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GroupStat, Reader), DecodeError) {
  use #(value_16, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(value_8, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  Ok(#(GroupStat(value_16:, value_8:), reader))
}
