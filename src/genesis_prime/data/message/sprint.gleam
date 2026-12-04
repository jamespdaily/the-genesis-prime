//// Message 0x017E (sprint), client to server: a stub that reads and writes nothing.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x017E

/// The body of message 0x017E.
pub type Sprint {
  Sprint(start: Int)
}

/// Not written yet.
pub fn encode(message: Sprint) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit("start", 1, message.start))
}

/// Not read yet.
pub fn decode(_body: BitArray) -> Result(Sprint, DecodeError) {
  Error(bit_stream.EndOfData)
}
