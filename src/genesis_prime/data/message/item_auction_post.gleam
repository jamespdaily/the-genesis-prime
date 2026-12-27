//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06DC (item_auction_post), client to server: the client posts an
//// item for auction. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x6dc` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x06DC

/// The body of message 0x06DC, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemAuctionPost {
  ItemAuctionPost(item_guid: Int, min_bid: Int, buyout: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ItemAuctionPost) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.write_unsigned("min_bid", message.min_bid, 64)
  |> bit_stream.write_unsigned("buyout", message.buyout, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemAuctionPost, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(min_bid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(buyout, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemAuctionPost(item_guid:, min_bid:, buyout:))
}
