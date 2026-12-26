//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x024B (commodity_order_removed), server to client: one of the
//// player commodity orders left the market, with why. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x24b` names the message.

import genesis_prime/data/message/auction_event_type.{type AuctionEventType}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import gleam/result

/// The message's number.
pub const message_id = 0x024B

/// The body of message 0x024B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CommodityOrderRemoved {
  CommodityOrderRemoved(order: CommodityOrder, event_type: AuctionEventType)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CommodityOrderRemoved) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> commodity_order.write(message.order)
  |> bit_stream.write_unsigned(
    "event_type",
    auction_event_type.to_value(message.event_type),
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CommodityOrderRemoved, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(order, reader) <- result.try(commodity_order.read(reader))
  use #(event_type, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let event_type = auction_event_type.from_value(event_type)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CommodityOrderRemoved(order:, event_type:))
}
