//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a /who term of kind 8: a faction, 166
//// Dominion or 167 Exile. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `0x140c1ed80` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type WhoTermFaction {
  WhoTermFaction(faction_id: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: WhoTermFaction) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 8, 4)
  |> bit_stream.write_unsigned("faction_id", record.faction_id, 14)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(WhoTermFaction, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 4, 8))
  use #(faction_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  Ok(#(WhoTermFaction(faction_id:), reader))
}
