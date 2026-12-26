//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: an auction search filter of kind 0:
//// property min. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x14009a620` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AuctionFilterPropertyMin {
  AuctionFilterPropertyMin(property_id: Int, value: Int)
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: AuctionFilterPropertyMin,
) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 0, 3)
  |> bit_stream.write_unsigned("property_id", record.property_id, 8)
  |> bit_stream.write_float32_bits("value", record.value)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AuctionFilterPropertyMin, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 3, 0))
  use #(property_id, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(value, reader) <- result.try(bit_stream.read_float32_bits(reader))
  Ok(#(AuctionFilterPropertyMin(property_id:, value:), reader))
}
