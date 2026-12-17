//// Message 0x0914 (ability_charges), server to client: the charges the player holds of
//// one ability.
////
//// Not generated yet: it writes nothing and reads nothing, so the test of its layout
//// fails at it.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0914

/// The body of message 0x0914, its fields in wire order.
pub type AbilityCharges {
  AbilityCharges(spell4_base_id: Int, charges: Int)
}

/// The message as the bytes of its body.
pub fn encode(_message: AbilityCharges) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body.
pub fn decode(_body: BitArray) -> Result(AbilityCharges, DecodeError) {
  Error(bit_stream.EndOfData)
}
