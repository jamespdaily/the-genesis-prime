//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0252 (good_contracts), server to client: the Good contracts of the day.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0252

/// The body of message 0x0252, its fields in wire order.
pub type GoodContracts {
  GoodContracts(field_1: Int, pvp_quest_id: Int, pve_quest_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: GoodContracts) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(GoodContracts, DecodeError) {
  Error(bit_stream.EndOfData)
}
