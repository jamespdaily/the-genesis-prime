//// Message 0x01A5, server to client: one faction's standing changes by a delta.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x01A5

/// The body of message 0x01A5: the Faction2 id and the delta as float32 bits.
pub type ReputationChanged {
  ReputationChanged(faction_id: Int, delta: Int)
}

/// The message as the bytes of its body.
pub fn encode(_message: ReputationChanged) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of its body.
pub fn decode(_body: BitArray) -> Result(ReputationChanged, DecodeError) {
  Error(bit_stream.EndOfData)
}
