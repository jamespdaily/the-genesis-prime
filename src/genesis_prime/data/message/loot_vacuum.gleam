//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01AD (loot_vacuum), client to server: the client's request to
//// take all loot in range. Its fields are listed in `schema.toml` with the
//// client's evidence.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x01AD

/// The body of message 0x01AD, its fields in wire order.
pub type LootVacuum {
  LootVacuum
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: LootVacuum) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(LootVacuum, DecodeError) {
  Error(bit_stream.EndOfData)
}
