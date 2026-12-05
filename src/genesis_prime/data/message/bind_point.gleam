//// Message 0x016D (bind_point), server to client: a stub that reads and writes nothing.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x016D

/// The body of message 0x016D.
pub type BindPoint {
  BindPoint(bind_point_id: Int)
}

/// Not written yet.
pub fn encode(message: BindPoint) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit("bind_point_id", 16, message.bind_point_id))
}

/// Not read yet.
pub fn decode(_body: BitArray) -> Result(BindPoint, DecodeError) {
  Error(bit_stream.EndOfData)
}
