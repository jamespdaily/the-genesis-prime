//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a /who term of kind 1: a Race id. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `0x140c1ed80` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type WhoTermRace {
  WhoTermRace(race_id: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: WhoTermRace) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 1, 4)
  |> bit_stream.write_unsigned("race_id", record.race_id, 14)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(WhoTermRace, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 4, 1))
  use #(race_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  Ok(#(WhoTermRace(race_id:), reader))
}
