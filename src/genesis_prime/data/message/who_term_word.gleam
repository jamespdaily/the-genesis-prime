//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a /who term of kind 7, a bare word: the
//// text with the race, path (4 when the word names no path), class, WorldZone
//// and second WorldZone it matches, each 0 for none. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `0x140c1ed80`
//// names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type WhoTermWord {
  WhoTermWord(
    text: String,
    race_id: Int,
    path: Int,
    class_id: Int,
    world_zone_id: Int,
    /// Open: Why does the client look the zone of a bare word up twice and send
    /// the second as 14 bits? The server ignores it (chat.who_terms,
    /// 0x140647c90).
    second_world_zone_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: WhoTermWord) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 7, 4)
  |> bit_stream.write_wide_text("text", record.text)
  |> bit_stream.write_unsigned("race_id", record.race_id, 14)
  |> bit_stream.write_unsigned("path", record.path, 3)
  |> bit_stream.write_unsigned("class_id", record.class_id, 14)
  |> bit_stream.write_unsigned("world_zone_id", record.world_zone_id, 15)
  |> bit_stream.write_unsigned(
    "second_world_zone_id",
    record.second_world_zone_id,
    14,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(WhoTermWord, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 4, 7))
  use #(text, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(race_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(class_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(world_zone_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    15,
  ))
  use #(second_world_zone_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  Ok(#(
    WhoTermWord(
      text:,
      race_id:,
      path:,
      class_id:,
      world_zone_id:,
      second_world_zone_id:,
    ),
    reader,
  ))
}
