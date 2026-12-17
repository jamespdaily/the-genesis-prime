//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one pair of the perk list of a guild's
//// data: a 14-bit id and a 32-bit float, which the client stores in a tree
//// with a deadline; which table the id names and whether the float is days is
//// open. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `0x14008d430` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildPerk {
  GuildPerk(
    /// Open: Which table's row does the 14-bit id name? The client stores it as
    /// the key of the guild's perk tree and GetPerks returns it; its table was
    /// not traced (0x14008d430).
    field_1: Int,
    /// Open: What does the float mean? The client stores it as the deadline of
    /// the perk in the guild's perk tree (0x14008d430).
    field_2: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GuildPerk) -> Writer {
  writer
  |> bit_stream.write_unsigned("field_1", record.field_1, 14)
  |> bit_stream.write_float32_bits("field_2", record.field_2)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GuildPerk, Reader), DecodeError) {
  use #(field_1, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(field_2, reader) <- result.try(bit_stream.read_float32_bits(reader))
  Ok(#(GuildPerk(field_1:, field_2:), reader))
}
