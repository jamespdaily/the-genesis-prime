//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x024C (commodity_info), server to client: one commodity's counts
//// and average prices of the best 1, 10 and 50 units of each side, and its
//// orders. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x24c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import gleam/result

/// The message's number.
pub const message_id = 0x024C

/// The body of message 0x024C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CommodityInfo {
  CommodityInfo(
    item_id: Int,
    buy_order_count: Int,
    buy_price_top_1: Int,
    buy_price_top_10: Int,
    buy_price_top_50: Int,
    sell_order_count: Int,
    sell_price_top_1: Int,
    sell_price_top_10: Int,
    sell_price_top_50: Int,
    orders: List(CommodityOrder),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CommodityInfo) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_id", message.item_id, 18)
  |> bit_stream.write_unsigned("buy_order_count", message.buy_order_count, 32)
  |> bit_stream.write_unsigned("buy_price_top_1", message.buy_price_top_1, 64)
  |> bit_stream.write_unsigned("buy_price_top_10", message.buy_price_top_10, 64)
  |> bit_stream.write_unsigned("buy_price_top_50", message.buy_price_top_50, 64)
  |> bit_stream.write_unsigned("sell_order_count", message.sell_order_count, 32)
  |> bit_stream.write_unsigned("sell_price_top_1", message.sell_price_top_1, 64)
  |> bit_stream.write_unsigned(
    "sell_price_top_10",
    message.sell_price_top_10,
    64,
  )
  |> bit_stream.write_unsigned(
    "sell_price_top_50",
    message.sell_price_top_50,
    64,
  )
  |> bit_stream.write_array("orders", message.orders, 32, commodity_order.write)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CommodityInfo, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(buy_order_count, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(buy_price_top_1, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(buy_price_top_10, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(buy_price_top_50, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(sell_order_count, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(sell_price_top_1, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(sell_price_top_10, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(sell_price_top_50, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(orders, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    commodity_order.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CommodityInfo(
    item_id:,
    buy_order_count:,
    buy_price_top_1:,
    buy_price_top_10:,
    buy_price_top_50:,
    sell_order_count:,
    sell_price_top_1:,
    sell_price_top_10:,
    sell_price_top_50:,
    orders:,
  ))
}
