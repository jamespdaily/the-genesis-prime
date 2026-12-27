//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0563 (item_auction_search_results), server to client: one page of
//// an item auction search: the total of the matches, the page and its
//// auctions. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x563` names the message.

import genesis_prime/data/message/auction_item.{type AuctionItem}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0563

/// The body of message 0x0563, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemAuctionSearchResults {
  ItemAuctionSearchResults(total: Int, page: Int, auctions: List(AuctionItem))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ItemAuctionSearchResults,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("total", message.total, 32)
  |> bit_stream.write_unsigned("page", message.page, 32)
  |> bit_stream.write_array(
    "auctions",
    message.auctions,
    32,
    auction_item.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemAuctionSearchResults, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(total, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(page, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(auctions, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    auction_item.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemAuctionSearchResults(total:, page:, auctions:))
}
