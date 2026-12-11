//// Stub: replaced by the module the schema generates.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/loot_master_entry.{type LootMasterEntry}

pub type LootItem {
  LootItem(
    loot_id: Int,
    loot_type: Int,
    item_id: Int,
    amount: Int,
    can_loot: Int,
    requires_roll: Int,
    master_only: Int,
    explosion: Int,
    roll_time_ms: Int,
    circuit_random: Int,
    glyph_random: Int,
    item_quality_id: Int,
    master_list: List(LootMasterEntry),
  )
}

pub fn write(writer writer: Writer, record _record: LootItem) -> Writer {
  writer
}

pub fn read(_reader: Reader) -> Result(#(LootItem, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
