//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: an auction search filter of kind 3:
//// quality. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `0x14009a620` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AuctionFilterQuality {
  AuctionFilterQuality(minimum: Int, maximum: Int)
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: AuctionFilterQuality,
) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 3, 3)
  |> bit_stream.write_unsigned("minimum", record.minimum, 4)
  |> bit_stream.write_unsigned("maximum", record.maximum, 4)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AuctionFilterQuality, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 3, 3))
  use #(minimum, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(maximum, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  Ok(#(AuctionFilterQuality(minimum:, maximum:), reader))
}
