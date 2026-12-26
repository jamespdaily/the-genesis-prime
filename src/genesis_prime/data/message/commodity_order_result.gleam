//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06DB (commodity_order_result), server to client: the result of a
//// posted commodity order, the order and the cost to post it. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x6db` names the message.

import genesis_prime/data/message/auction_post_result.{type AuctionPostResult}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import gleam/result

/// The message's number.
pub const message_id = 0x06DB

/// The body of message 0x06DB, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CommodityOrderResult {
  CommodityOrderResult(
    result: AuctionPostResult,
    order: CommodityOrder,
    cost: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CommodityOrderResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "result",
    auction_post_result.to_value(message.result),
    8,
  )
  |> commodity_order.write(message.order)
  |> bit_stream.write_unsigned("cost", message.cost, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CommodityOrderResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  let result = auction_post_result.from_value(result)
  use #(order, reader) <- result.try(commodity_order.read(reader))
  use #(cost, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CommodityOrderResult(result:, order:, cost:))
}
