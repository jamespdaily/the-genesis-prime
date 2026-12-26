//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one commodity order: the id (0 for one that
//// is not posted), the item, the count left, the price per unit and the same
//// price again, the buy and at-once flags, and the list and expiration times
//// as absolute FILETIMEs. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `0x140099bb0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type CommodityOrder {
  CommodityOrder(
    order_id: Int,
    item_id: Int,
    count: Int,
    price_per_unit: Int,
    price_per_unit_again: Int,
    is_buy: Int,
    force_immediate: Int,
    list_time: Int,
    expiration_time: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: CommodityOrder) -> Writer {
  writer
  |> bit_stream.write_unsigned("order_id", record.order_id, 64)
  |> bit_stream.write_unsigned("item_id", record.item_id, 18)
  |> bit_stream.write_unsigned("count", record.count, 32)
  |> bit_stream.write_unsigned("price_per_unit", record.price_per_unit, 64)
  |> bit_stream.write_unsigned(
    "price_per_unit_again",
    record.price_per_unit_again,
    64,
  )
  |> bit_stream.write_unsigned("is_buy", record.is_buy, 1)
  |> bit_stream.write_unsigned("force_immediate", record.force_immediate, 1)
  |> bit_stream.write_unsigned("list_time", record.list_time, 64)
  |> bit_stream.write_unsigned("expiration_time", record.expiration_time, 64)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(CommodityOrder, Reader), DecodeError) {
  use #(order_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(price_per_unit, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(price_per_unit_again, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(is_buy, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(force_immediate, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(list_time, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(expiration_time, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  Ok(#(
    CommodityOrder(
      order_id:,
      item_id:,
      count:,
      price_per_unit:,
      price_per_unit_again:,
      is_buy:,
      force_immediate:,
      list_time:,
      expiration_time:,
    ),
    reader,
  ))
}
