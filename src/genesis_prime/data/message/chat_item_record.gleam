//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a chat item record as ReadChatItemRecord
//// 0x140085790 reads it, the data of a chat format of type 8 and each item
//// record of message 0x1c2: the item's GUID and id, the crafter's character
//// id, the random-stat word, the rune slots, the rune value, the level-scaling
//// input, the budget item id, the stat multipliers and the socketed rune item
//// ids, with two values nothing reads. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `0x140085790` names the
//// record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type ChatItemRecord {
  ChatItemRecord(
    item_guid: Int,
    item_id: Int,
    crafter_character_id: Int,
    random_stats: Int,
    rune_slots: Int,
    /// Open: What reads the 64-bit rune value's 4-bit part and three 10-bit
    /// parts in the current item format, and what does retail send for a new
    /// item? BuildChatItemLink splits it so (0x1404112e0) and no reader of the
    /// unpacked parts was found; message 0x111 carries the same value
    /// (shared_item.field_10).
    /// Safe by `0x140085790`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_6: Int,
    /// Open: What does the item record's 32-bit value at position 7 mean?
    /// ReadChatItemRecord reads it and no use of it was found (0x1404112e0 does
    /// not read it).
    /// Safe by `0x140085790`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_7: Int,
    /// Open: What must the server send in the level-scaling input for an item
    /// whose Item2 flags bit 20 asks for a power level override? The client
    /// reads its low 16 bits as that override and its bits 16 to 23 as a
    /// quality override (0x140445320, 0x1404112e0); 0 shows the row's own level
    /// and quality, scaled by the player's level (message 0x111 carries the
    /// same value, shared_item.field_27).
    /// Safe by `0x140085790`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_8: Int,
    /// Open: What does the item record's 8-bit value at position 9 mean?
    /// ReadChatItemRecord reads it and no use of it was found (0x1404112e0 does
    /// not read it).
    /// Safe by `0x140085790`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_9: Int,
    budget_item_id: Int,
    stat_multipliers: List(Int),
    socketed_rune_item_ids: List(Int),
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: ChatItemRecord) -> Writer {
  writer
  |> bit_stream.write_unsigned("item_guid", record.item_guid, 64)
  |> bit_stream.write_unsigned("item_id", record.item_id, 18)
  |> bit_stream.write_unsigned(
    "crafter_character_id",
    record.crafter_character_id,
    64,
  )
  |> bit_stream.write_unsigned("random_stats", record.random_stats, 64)
  |> bit_stream.write_unsigned("rune_slots", record.rune_slots, 32)
  |> bit_stream.write_unsigned("field_6", record.field_6, 64)
  |> bit_stream.write_unsigned("field_7", record.field_7, 32)
  |> bit_stream.write_unsigned("field_8", record.field_8, 32)
  |> bit_stream.write_unsigned("field_9", record.field_9, 8)
  |> bit_stream.write_unsigned("budget_item_id", record.budget_item_id, 18)
  |> bit_stream.write_unsigned_array(
    "stat_multipliers",
    record.stat_multipliers,
    3,
    32,
  )
  |> bit_stream.write_unsigned_array(
    "socketed_rune_item_ids",
    record.socketed_rune_item_ids,
    4,
    32,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(ChatItemRecord, Reader), DecodeError) {
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(crafter_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(random_stats, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(rune_slots, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_6, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(field_7, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_8, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_9, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(budget_item_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use #(stat_multipliers, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    3,
    32,
  ))
  use #(socketed_rune_item_ids, reader) <- result.try(
    bit_stream.read_unsigned_array(reader, 4, 32),
  )
  Ok(#(
    ChatItemRecord(
      item_guid:,
      item_id:,
      crafter_character_id:,
      random_stats:,
      rune_slots:,
      field_6:,
      field_7:,
      field_8:,
      field_9:,
      budget_item_id:,
      stat_multipliers:,
      socketed_rune_item_ids:,
    ),
    reader,
  ))
}
