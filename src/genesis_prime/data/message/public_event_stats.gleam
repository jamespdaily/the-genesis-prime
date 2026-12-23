//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a stats block of a public event: the mask
//// of the stats held and their values. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `0x14007b930` names the
//// record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type PublicEventStats {
  PublicEventStats(mask: Int, values: List(Int))
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: PublicEventStats) -> Writer {
  writer
  |> bit_stream.write_unsigned("mask", record.mask, 32)
  |> bit_stream.write_unsigned_array("values", record.values, 5, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(PublicEventStats, Reader), DecodeError) {
  use #(mask, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(values, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    5,
    32,
  ))
  Ok(#(PublicEventStats(mask:, values:), reader))
}
