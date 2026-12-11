//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one loot of the 0x07F2 list: the loot id,
//// the loot type (0 an item, 2 and 9 a currency, 6 a virtual item, 7 a loot
//// spell, 8 an account item), the id in that type's table, the amount, the
//// can-loot, requires-roll, one bit of no traced use and an explosion bit, the
//// roll time in milliseconds, three values of no traced use and the
//// master-loot candidates (opcode.0x7f2). Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `0x1400a4920`
//// names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/loot_master_entry.{type LootMasterEntry}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type LootItem {
  LootItem(
    loot_id: Int,
    loot_type: Int,
    item_id: Int,
    amount: Int,
    can_loot: Int,
    requires_roll: Int,
    /// Open: What does the client do with the third bit? 0x1405fe2f0 copies it
    /// to the entry's 0x50 and no use of it was found; Eldan's lead is that it
    /// marks loot only the master looter may take (0x1400a4920).
    master_only: Int,
    /// Open: What does the client do with the item's explosion bit? 0x1405fe2f0
    /// copies it to the entry's 0x48 and no use of it was found (0x1400a4920).
    explosion: Int,
    roll_time_ms: Int,
    /// Open: What does the client do with the 64-bit value? 0x1405fe2f0 copies
    /// it into the entry and no use of it was found; Eldan's lead is that it is
    /// the random circuit data of a loot (0x1400a4920).
    circuit_random: Int,
    /// Open: What does the client do with the first of the two 32-bit values?
    /// 0x1405fe2f0 copies it into the entry and no use of it was found; Eldan's
    /// lead is that it is the random glyph data of a loot (0x1400a4920).
    glyph_random: Int,
    /// Open: What does the client do with the second of the two 32-bit values?
    /// 0x1405fe2f0 copies it into the entry and no use of it was found; Eldan's
    /// lead is that it is an Item2 quality id (0x1400a4920).
    item_quality_id: Int,
    master_list: List(LootMasterEntry),
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: LootItem) -> Writer {
  writer
  |> bit_stream.write_unsigned("loot_id", record.loot_id, 32)
  |> bit_stream.write_unsigned("loot_type", record.loot_type, 32)
  |> bit_stream.write_unsigned("item_id", record.item_id, 32)
  |> bit_stream.write_unsigned("amount", record.amount, 32)
  |> bit_stream.write_unsigned("can_loot", record.can_loot, 1)
  |> bit_stream.write_unsigned("requires_roll", record.requires_roll, 1)
  |> bit_stream.write_unsigned("master_only", record.master_only, 1)
  |> bit_stream.write_unsigned("explosion", record.explosion, 1)
  |> bit_stream.write_unsigned("roll_time_ms", record.roll_time_ms, 32)
  |> bit_stream.write_unsigned("circuit_random", record.circuit_random, 64)
  |> bit_stream.write_unsigned("glyph_random", record.glyph_random, 32)
  |> bit_stream.write_unsigned("item_quality_id", record.item_quality_id, 32)
  |> bit_stream.write_array(
    "master_list",
    record.master_list,
    32,
    loot_master_entry.write,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(LootItem, Reader), DecodeError) {
  use #(loot_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(loot_type, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(amount, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(can_loot, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(requires_roll, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(master_only, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(explosion, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(roll_time_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(circuit_random, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(glyph_random, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_quality_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(master_list, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    loot_master_entry.read,
  ))
  Ok(#(
    LootItem(
      loot_id:,
      loot_type:,
      item_id:,
      amount:,
      can_loot:,
      requires_roll:,
      master_only:,
      explosion:,
      roll_time_ms:,
      circuit_random:,
      glyph_random:,
      item_quality_id:,
      master_list:,
    ),
    reader,
  ))
}
