//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one price of a store offer in one account
//// currency, with its discount and the times it runs. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `0x1400a0d20`
//// names the record.

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type StoreOfferPrice {
  StoreOfferPrice(
    account_currency_type_id: Int,
    price: Int,
    discount_type: Int,
    discount: Int,
    start_time: Int,
    end_time: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: StoreOfferPrice) -> Writer {
  writer
  |> bit_stream.write_unsigned(
    "account_currency_type_id",
    record.account_currency_type_id,
    5,
  )
  |> bit_stream.write_float32_bits("price", record.price)
  |> bit_stream.write_unsigned("discount_type", record.discount_type, 2)
  |> bit_stream.write_float32_bits("discount", record.discount)
  |> bit_stream.write_unsigned("start_time", record.start_time, 64)
  |> bit_stream.write_unsigned("end_time", record.end_time, 64)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(StoreOfferPrice, Reader), DecodeError) {
  use #(account_currency_type_id, reader) <- result.try(
    bit_stream.read_unsigned(reader, 5),
  )
  use #(price, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(discount_type, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(discount, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(start_time, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(end_time, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  Ok(#(
    StoreOfferPrice(
      account_currency_type_id:,
      price:,
      discount_type:,
      discount:,
      start_time:,
      end_time:,
    ),
    reader,
  ))
}

/// What this record's codec leaves unhandled, which the coverage measure prints.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Item store",
      missing: "when a sale of the retail store ended is not in the offer list, so a discounted price does not end",
    ),
  ]
}
