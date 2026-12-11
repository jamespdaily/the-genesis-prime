//// Stub: replaced by the module the schema generates.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x08A1

pub type LootRemove {
  LootRemove(owner_unit_id: Int)
}

pub fn encode(_message: LootRemove) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(LootRemove, DecodeError) {
  Error(bit_stream.EndOfData)
}
