//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: an auction search filter of kind 4: rune
//// slot. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `0x14009a620` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AuctionFilterRuneSlot {
  AuctionFilterRuneSlot(rune_type: Int, count: Int)
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: AuctionFilterRuneSlot,
) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 4, 3)
  |> bit_stream.write_unsigned("rune_type", record.rune_type, 5)
  |> bit_stream.write_unsigned("count", record.count, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AuctionFilterRuneSlot, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 3, 4))
  use #(rune_type, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(AuctionFilterRuneSlot(rune_type:, count:), reader))
}
