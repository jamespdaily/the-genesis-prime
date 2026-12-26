//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0093 (commodity_order_cancel), client to server: the client
//// cancels one of its posted commodity orders. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `opcode.0x93`
//// names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0093

/// The body of message 0x0093, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CommodityOrderCancel {
  CommodityOrderCancel(order_id: Int, item_id: Int, is_buy: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CommodityOrderCancel) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("order_id", message.order_id, 64)
  |> bit_stream.write_unsigned("item_id", message.item_id, 18)
  |> bit_stream.write_unsigned("is_buy", message.is_buy, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CommodityOrderCancel, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(order_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(is_buy, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CommodityOrderCancel(order_id:, item_id:, is_buy:))
}
