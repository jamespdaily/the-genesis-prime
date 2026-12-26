//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one thing a store offer holds: an account
//// item and how many of it. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `0x1400a0c90` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type StoreOfferItem {
  StoreOfferItem(account_item_id: Int, count: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: StoreOfferItem) -> Writer {
  writer
  |> bit_stream.write_constant("item_type", 0, 32)
  |> bit_stream.write_unsigned("account_item_id", record.account_item_id, 15)
  |> bit_stream.write_unsigned("count", record.count, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(StoreOfferItem, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "item_type", 32, 0))
  use #(account_item_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    15,
  ))
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(StoreOfferItem(account_item_id:, count:), reader))
}
