//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06DA (commodity_order_post), client to server: the client posts a
//// commodity buy or sell order, or buys or sells at once. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x6da` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import gleam/result

/// The message's number.
pub const message_id = 0x06DA

/// The body of message 0x06DA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CommodityOrderPost {
  CommodityOrderPost(order: CommodityOrder)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CommodityOrderPost) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> commodity_order.write(message.order)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CommodityOrderPost, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(order, reader) <- result.try(commodity_order.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CommodityOrderPost(order:))
}
