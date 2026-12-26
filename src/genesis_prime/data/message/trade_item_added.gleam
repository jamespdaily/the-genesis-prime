//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x018E (trade_item_added), server to client: one item a side added
//// to the open trade: the entry the client names to take it back, the unit of
//// the side that offers it, the item as the other side is shown it, and five
//// multipliers of its stats, 1.0 each for an item no one crafted. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x18e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x018E

/// The body of message 0x018E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeItemAdded {
  TradeItemAdded(
    entry_id: Int,
    owner_unit_id: Int,
    item_id: Int,
    item_guid: Int,
    quantity: Int,
    random_stats: Int,
    rune_slots: Int,
    /// Open: What does the offered item's 4+3x10-bit value hold? It is the item
    /// record's 64-bit rune value, whose unpacked parts have no found reader
    /// (opcode.0x111.shared_item_fields); the server sends what it sends in an
    /// item record.
    value: Int,
    budget_item_id: Int,
    stat_multiplier_1: Int,
    stat_multiplier_2: Int,
    stat_multiplier_3: Int,
    stat_multiplier_4: Int,
    stat_multiplier_5: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeItemAdded) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("entry_id", message.entry_id, 32)
  |> bit_stream.write_unsigned("owner_unit_id", message.owner_unit_id, 32)
  |> bit_stream.write_unsigned("item_id", message.item_id, 18)
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.write_unsigned("quantity", message.quantity, 32)
  |> bit_stream.write_unsigned("random_stats", message.random_stats, 64)
  |> bit_stream.write_unsigned("rune_slots", message.rune_slots, 32)
  |> bit_stream.write_unsigned("value", message.value, 64)
  |> bit_stream.write_unsigned("budget_item_id", message.budget_item_id, 18)
  |> bit_stream.write_float32_bits(
    "stat_multiplier_1",
    message.stat_multiplier_1,
  )
  |> bit_stream.write_float32_bits(
    "stat_multiplier_2",
    message.stat_multiplier_2,
  )
  |> bit_stream.write_float32_bits(
    "stat_multiplier_3",
    message.stat_multiplier_3,
  )
  |> bit_stream.write_float32_bits(
    "stat_multiplier_4",
    message.stat_multiplier_4,
  )
  |> bit_stream.write_float32_bits(
    "stat_multiplier_5",
    message.stat_multiplier_5,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeItemAdded, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entry_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(owner_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(quantity, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(random_stats, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(rune_slots, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(value, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(budget_item_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use #(stat_multiplier_1, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(stat_multiplier_2, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(stat_multiplier_3, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(stat_multiplier_4, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(stat_multiplier_5, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeItemAdded(
    entry_id:,
    owner_unit_id:,
    item_id:,
    item_guid:,
    quantity:,
    random_stats:,
    rune_slots:,
    value:,
    budget_item_id:,
    stat_multiplier_1:,
    stat_multiplier_2:,
    stat_multiplier_3:,
    stat_multiplier_4:,
    stat_multiplier_5:,
  ))
}
