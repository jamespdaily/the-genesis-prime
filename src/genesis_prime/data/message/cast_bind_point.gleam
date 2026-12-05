//// Message 0x0098 (cast_bind_point), client to server: a stub that reads and writes nothing.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0098

/// The body of message 0x0098.
pub type CastBindPoint {
  CastBindPoint(client_cast_id: Int, target_unit_id: Int)
}

/// Not written yet.
pub fn encode(message: CastBindPoint) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit("client_cast_id", 32, message.client_cast_id))
}

/// Not read yet.
pub fn decode(_body: BitArray) -> Result(CastBindPoint, DecodeError) {
  Error(bit_stream.EndOfData)
}
