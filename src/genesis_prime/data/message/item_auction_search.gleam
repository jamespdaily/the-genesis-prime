//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07DC (item_auction_search), client to server: the client searches
//// the item auctions: by one of a family, a category, a type or a list of
//// items, with filters, flags (bit 1 reverses), a sort, the sort's property
//// and a page. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x7dc` names the message.

import genesis_prime/data/message/auction_filter.{type AuctionFilter}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x07DC

/// The body of message 0x07DC, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemAuctionSearch {
  ItemAuctionSearch(
    family_id: Int,
    category_id: Int,
    type_id: Int,
    item_ids: List(Int),
    filters: List(AuctionFilter),
    flags: Int,
    sort: Int,
    sort_property: Int,
    page: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ItemAuctionSearch) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("family_id", message.family_id, 14)
  |> bit_stream.write_unsigned("category_id", message.category_id, 14)
  |> bit_stream.write_unsigned("type_id", message.type_id, 14)
  |> bit_stream.write_unsigned_array("item_ids", message.item_ids, 32, 32)
  |> bit_stream.write_array(
    "filters",
    message.filters,
    32,
    auction_filter.write,
  )
  |> bit_stream.write_unsigned("flags", message.flags, 32)
  |> bit_stream.write_unsigned("sort", message.sort, 3)
  |> bit_stream.write_unsigned("sort_property", message.sort_property, 8)
  |> bit_stream.write_unsigned("page", message.page, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemAuctionSearch, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(family_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(category_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(type_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(item_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    32,
    32,
  ))
  use #(filters, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    auction_filter.read,
  ))
  use #(flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(sort, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(sort_property, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(page, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemAuctionSearch(
    family_id:,
    category_id:,
    type_id:,
    item_ids:,
    filters:,
    flags:,
    sort:,
    sort_property:,
    page:,
  ))
}
