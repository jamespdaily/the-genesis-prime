//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x026A (credd_exchange_info), server to client: the CREDD exchange:
//// the count of buy orders and their three prices, the same of sell orders,
//// and the player's own orders, sent as none. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x26a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x026A

/// The body of message 0x026A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CreddExchangeInfo {
  CreddExchangeInfo(
    buy_order_count: Int,
    buy_price_top_1: Int,
    buy_price_top_10: Int,
    buy_price_top_50: Int,
    sell_order_count: Int,
    sell_price_top_1: Int,
    sell_price_top_10: Int,
    sell_price_top_50: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CreddExchangeInfo) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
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
  |> bit_stream.write_constant("no_orders", 0, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CreddExchangeInfo, DecodeError) {
  let reader = bit_stream.new_reader(body)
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
  use reader <- result.try(bit_stream.read_constant(reader, "no_orders", 32, 0))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CreddExchangeInfo(
    buy_order_count:,
    buy_price_top_1:,
    buy_price_top_10:,
    buy_price_top_50:,
    sell_order_count:,
    sell_price_top_1:,
    sell_price_top_10:,
    sell_price_top_50:,
  ))
}
