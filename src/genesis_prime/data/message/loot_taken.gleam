//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x08A5 (loot_taken), server to client: one item of loot taken.
//// Its fields are listed in `schema.toml` with the client's evidence.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/loot_item.{type LootItem}

/// The message's number.
pub const message_id = 0x08A5

/// The body of message 0x08A5, its fields in wire order.
pub type LootTaken {
  LootTaken(owner_unit_id: Int, looter_unit_id: Int, item: LootItem)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: LootTaken) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(LootTaken, DecodeError) {
  Error(bit_stream.EndOfData)
}
