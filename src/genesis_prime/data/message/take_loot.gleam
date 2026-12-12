//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x014F (take_loot), client to server: the client's take of loot. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x14f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x014F

/// The body of message 0x014F, its fields in wire order.
pub type TakeLoot {
  TakeLoot(owner_unit_id: Int, loot_id: Int, one_item: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: TakeLoot) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(TakeLoot, DecodeError) {
  Error(bit_stream.EndOfData)
}
