//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a /who term of kind 0, a level range: the
//// lowest level and the highest level plus 1, so the top is exclusive
//// (chat.who_terms). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x140c1ed80` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type WhoTermLevel {
  WhoTermLevel(lowest: Int, top: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: WhoTermLevel) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 0, 4)
  |> bit_stream.write_unsigned("lowest", record.lowest, 32)
  |> bit_stream.write_unsigned("top", record.top, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(WhoTermLevel, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 4, 0))
  use #(lowest, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(top, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(WhoTermLevel(lowest:, top:), reader))
}
