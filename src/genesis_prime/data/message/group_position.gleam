//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: where one group member stands: three 32-bit
//// floats. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x469` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupPosition {
  GroupPosition(x: Int, y: Int, z: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GroupPosition) -> Writer {
  writer
  |> bit_stream.write_float32_bits("x", record.x)
  |> bit_stream.write_float32_bits("y", record.y)
  |> bit_stream.write_float32_bits("z", record.z)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GroupPosition, Reader), DecodeError) {
  use #(x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(z, reader) <- result.try(bit_stream.read_float32_bits(reader))
  Ok(#(GroupPosition(x:, y:, z:), reader))
}
