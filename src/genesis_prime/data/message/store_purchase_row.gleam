//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one purchase of the history: its id, when
//// it was made, what was paid, the offer's name and whether it was refunded.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `0x1400a14c0` names the record.

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type StorePurchaseRow {
  StorePurchaseRow(
    purchase_id: Int,
    purchased_at: Int,
    account_currency_type_id: Int,
    real_currency: Int,
    price: Int,
    offer_name: String,
    refunded: Int,
    refunded_at: Int,
    quantity: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: StorePurchaseRow) -> Writer {
  writer
  |> bit_stream.write_unsigned("purchase_id", record.purchase_id, 64)
  |> bit_stream.write_unsigned("purchased_at", record.purchased_at, 64)
  |> bit_stream.write_unsigned(
    "account_currency_type_id",
    record.account_currency_type_id,
    5,
  )
  |> bit_stream.write_unsigned("real_currency", record.real_currency, 3)
  |> bit_stream.write_float32_bits("price", record.price)
  |> bit_stream.write_wide_text("offer_name", record.offer_name)
  |> bit_stream.write_unsigned("refunded", record.refunded, 1)
  |> bit_stream.write_unsigned("refunded_at", record.refunded_at, 64)
  |> bit_stream.write_unsigned("quantity", record.quantity, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(StorePurchaseRow, Reader), DecodeError) {
  use #(purchase_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(purchased_at, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(account_currency_type_id, reader) <- result.try(
    bit_stream.read_unsigned(reader, 5),
  )
  use #(real_currency, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(price, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(offer_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(refunded, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(refunded_at, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(quantity, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    StorePurchaseRow(
      purchase_id:,
      purchased_at:,
      account_currency_type_id:,
      real_currency:,
      price:,
      offer_name:,
      refunded:,
      refunded_at:,
      quantity:,
    ),
    reader,
  ))
}

/// What this record's codec leaves unhandled, which the coverage measure prints.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Item store",
      missing: "no purchase is refunded and none is made for real money, so each history row is sent with no real currency, not refunded and quantity 1",
    ),
  ]
}
