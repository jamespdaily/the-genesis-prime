//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a /who term of kind 2: a path, 0 Soldier, 1
//// Settler, 2 Scientist, 3 Explorer. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `0x140c1ed80` names the
//// record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type WhoTermPath {
  WhoTermPath(path: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: WhoTermPath) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 2, 4)
  |> bit_stream.write_unsigned("path", record.path, 3)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(WhoTermPath, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 4, 2))
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  Ok(#(WhoTermPath(path:), reader))
}
