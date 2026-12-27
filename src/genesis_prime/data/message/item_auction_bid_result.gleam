//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0560 (item_auction_bid_result), server to client: the result of a
//// bid or a buyout, with the auction. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x560` names the
//// message.

import genesis_prime/data/message/auction_item.{type AuctionItem}
import genesis_prime/data/message/auction_post_result.{type AuctionPostResult}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0560

/// The body of message 0x0560, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemAuctionBidResult {
  ItemAuctionBidResult(result: AuctionPostResult, auction: AuctionItem)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ItemAuctionBidResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "result",
    auction_post_result.to_value(message.result),
    8,
  )
  |> auction_item.write(message.auction)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemAuctionBidResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  let result = auction_post_result.from_value(result)
  use #(auction, reader) <- result.try(auction_item.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemAuctionBidResult(result:, auction:))
}
