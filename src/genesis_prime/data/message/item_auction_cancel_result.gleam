//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0565 (item_auction_cancel_result), server to client: the result
//// of cancelling an item auction: the auction, then the result. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x565` names the message.

import genesis_prime/data/message/auction_item.{type AuctionItem}
import genesis_prime/data/message/auction_post_result.{type AuctionPostResult}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0565

/// The body of message 0x0565, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemAuctionCancelResult {
  ItemAuctionCancelResult(auction: AuctionItem, result: AuctionPostResult)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ItemAuctionCancelResult,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> auction_item.write(message.auction)
  |> bit_stream.write_unsigned(
    "result",
    auction_post_result.to_value(message.result),
    8,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemAuctionCancelResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(auction, reader) <- result.try(auction_item.read(reader))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  let result = auction_post_result.from_value(result)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemAuctionCancelResult(auction:, result:))
}
