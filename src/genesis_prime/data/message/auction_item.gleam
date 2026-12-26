//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one item auction as the client's reader
//// takes it: its id, the seller, the minimum bid, the buyout (0 for none), the
//// current bid, the top bidder, the seconds left, then the item's id, count
//// and words. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x140099c90` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AuctionItem {
  AuctionItem(
    auction_id: Int,
    seller_character_id: Int,
    buyout: Int,
    min_bid: Int,
    current_bid: Int,
    top_bidder_character_id: Int,
    seconds_left: Int,
    item_id: Int,
    stack_count: Int,
    budget_item_id: Int,
    stat_multipliers: List(Int),
    random_stats: Int,
    rune_slots: Int,
    /// Open: What reads the parts of an item's 64-bit rune value? No reader of
    /// the unpacked parts was found (opcode.0x111.shared_item_fields); the
    /// server sends what it sends in an item record.
    rune_value: Int,
    /// Open: What is the last 32-bit word of an auction record? The client's
    /// reader takes it and no use of it was found; the server sends 0, a guess.
    last_word: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: AuctionItem) -> Writer {
  writer
  |> bit_stream.write_unsigned("auction_id", record.auction_id, 64)
  |> bit_stream.write_unsigned(
    "seller_character_id",
    record.seller_character_id,
    64,
  )
  |> bit_stream.write_unsigned("buyout", record.buyout, 64)
  |> bit_stream.write_unsigned("min_bid", record.min_bid, 64)
  |> bit_stream.write_unsigned("current_bid", record.current_bid, 64)
  |> bit_stream.write_unsigned(
    "top_bidder_character_id",
    record.top_bidder_character_id,
    64,
  )
  |> bit_stream.write_unsigned("seconds_left", record.seconds_left, 64)
  |> bit_stream.write_unsigned("item_id", record.item_id, 18)
  |> bit_stream.write_unsigned("stack_count", record.stack_count, 32)
  |> bit_stream.write_unsigned("budget_item_id", record.budget_item_id, 18)
  |> bit_stream.write_unsigned_array(
    "stat_multipliers",
    record.stat_multipliers,
    3,
    32,
  )
  |> bit_stream.write_unsigned("random_stats", record.random_stats, 64)
  |> bit_stream.write_unsigned("rune_slots", record.rune_slots, 32)
  |> bit_stream.write_unsigned("rune_value", record.rune_value, 64)
  |> bit_stream.write_unsigned("last_word", record.last_word, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(AuctionItem, Reader), DecodeError) {
  use #(auction_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(seller_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(buyout, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(min_bid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(current_bid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(top_bidder_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(seconds_left, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(stack_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(budget_item_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use #(stat_multipliers, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    3,
    32,
  ))
  use #(random_stats, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(rune_slots, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(rune_value, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(last_word, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    AuctionItem(
      auction_id:,
      seller_character_id:,
      buyout:,
      min_bid:,
      current_bid:,
      top_bidder_character_id:,
      seconds_left:,
      item_id:,
      stack_count:,
      budget_item_id:,
      stat_multipliers:,
      random_stats:,
      rune_slots:,
      rune_value:,
      last_word:,
    ),
    reader,
  ))
}
