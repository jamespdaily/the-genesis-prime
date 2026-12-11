//// Stub: replaced by the module the schema generates.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/loot_item.{type LootItem}

pub const message_id = 0x07F2

pub type LootNotify {
  LootNotify(
    owner_unit_id: Int,
    parent_unit_id: Int,
    explosion: Int,
    items: List(LootItem),
  )
}

pub fn encode(_message: LootNotify) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(LootNotify, DecodeError) {
  Error(bit_stream.EndOfData)
}
