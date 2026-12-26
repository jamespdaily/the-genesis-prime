//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x024A (commodity_order_filled), server to client: one of the
//// player commodity orders was partly filled: the order with the count left,
//// and how many were bought or sold. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x24a` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import gleam/result

/// The message's number.
pub const message_id = 0x024A

/// The body of message 0x024A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CommodityOrderFilled {
  CommodityOrderFilled(order: CommodityOrder, filled_count: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CommodityOrderFilled) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> commodity_order.write(message.order)
  |> bit_stream.write_unsigned("filled_count", message.filled_count, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CommodityOrderFilled, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(order, reader) <- result.try(commodity_order.read(reader))
  use #(filled_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CommodityOrderFilled(order:, filled_count:))
}
