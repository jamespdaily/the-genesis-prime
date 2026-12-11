//// Stub: replaced by the module the schema generates.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}

pub const message_id = 0x0262

pub type UnitCreatePinata {
  UnitCreatePinata(
    unit_id: Int,
    creature_id: Int,
    item_id: Int,
    item_count: Int,
    loot_type: Int,
    tail: UnitCreateTail,
  )
}

pub fn encode(_message: UnitCreatePinata) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(UnitCreatePinata, DecodeError) {
  Error(bit_stream.EndOfData)
}
