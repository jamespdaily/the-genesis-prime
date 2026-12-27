//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0561 (item_auction_expired), server to client: one of the
//// player's auctions ran out unsold. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x561` names the
//// message.

import genesis_prime/data/message/auction_item.{type AuctionItem}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0561

/// The body of message 0x0561, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemAuctionExpired {
  ItemAuctionExpired(auction: AuctionItem)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ItemAuctionExpired) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> auction_item.write(message.auction)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemAuctionExpired, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(auction, reader) <- result.try(auction_item.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemAuctionExpired(auction:))
}
