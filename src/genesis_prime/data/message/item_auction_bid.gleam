//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x055E (item_auction_bid), client to server: the client bids on an
//// item auction; a bid equal to the buyout buys it. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x55e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x055E

/// The body of message 0x055E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemAuctionBid {
  ItemAuctionBid(item_id: Int, auction_id: Int, bid: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ItemAuctionBid) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_id", message.item_id, 18)
  |> bit_stream.write_unsigned("auction_id", message.auction_id, 64)
  |> bit_stream.write_unsigned("bid", message.bid, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemAuctionBid, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(auction_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(bid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemAuctionBid(item_id:, auction_id:, bid:))
}
