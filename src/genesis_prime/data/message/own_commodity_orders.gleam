//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x064C (own_commodity_orders), server to client: the player own
//// commodity orders, which replace the list the client holds. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x64c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import gleam/result

/// The message's number.
pub const message_id = 0x064C

/// The body of message 0x064C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type OwnCommodityOrders {
  OwnCommodityOrders(orders: List(CommodityOrder))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: OwnCommodityOrders) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array("orders", message.orders, 32, commodity_order.write)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(OwnCommodityOrders, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(orders, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    commodity_order.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(OwnCommodityOrders(orders:))
}
