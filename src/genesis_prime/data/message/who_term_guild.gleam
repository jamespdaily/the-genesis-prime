//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a /who term of kind 5: the guild text as
//// typed. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `0x140c1ed80` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type WhoTermGuild {
  WhoTermGuild(text: String)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: WhoTermGuild) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 5, 4)
  |> bit_stream.write_wide_text("text", record.text)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(WhoTermGuild, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 4, 5))
  use #(text, reader) <- result.try(bit_stream.read_wide_text(reader))
  Ok(#(WhoTermGuild(text:), reader))
}
