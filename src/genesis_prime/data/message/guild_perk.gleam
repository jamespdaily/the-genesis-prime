//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one active perk of a guild's data: the
//// GuildPerk id and the days from now until it ends. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `0x14008d430`
//// names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildPerk {
  GuildPerk(perk_id: Int, days_left: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GuildPerk) -> Writer {
  writer
  |> bit_stream.write_unsigned("perk_id", record.perk_id, 14)
  |> bit_stream.write_float32_bits("days_left", record.days_left)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GuildPerk, Reader), DecodeError) {
  use #(perk_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(days_left, reader) <- result.try(bit_stream.read_float32_bits(reader))
  Ok(#(GuildPerk(perk_id:, days_left:), reader))
}
