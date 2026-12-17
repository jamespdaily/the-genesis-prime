//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one part of a guild standard (the banner):
//// the part's id and its three colour ids, each in 14 bits; the client reads
//// them as idPart and idColor1 to idColor3 of the standard table the Guild
//// window builds. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x140090470` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildStandardPart {
  GuildStandardPart(part_id: Int, color_1: Int, color_2: Int, color_3: Int)
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: GuildStandardPart,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("part_id", record.part_id, 14)
  |> bit_stream.write_unsigned("color_1", record.color_1, 14)
  |> bit_stream.write_unsigned("color_2", record.color_2, 14)
  |> bit_stream.write_unsigned("color_3", record.color_3, 14)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(GuildStandardPart, Reader), DecodeError) {
  use #(part_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(color_1, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(color_2, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(color_3, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  Ok(#(GuildStandardPart(part_id:, color_1:, color_2:, color_3:), reader))
}
