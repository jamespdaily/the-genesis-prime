//// Stub of the generated module of message 0x0857; the generated module
//// replaces it. It writes and reads nothing yet.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0857

/// The body of message 0x0857, its fields in wire order.
pub type TradeskillLearn {
  TradeskillLearn(learn_id: Int, replaced_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: TradeskillLearn) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(field: "learn_id", expected: 0, actual: 0))
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(TradeskillLearn, DecodeError) {
  Error(bit_stream.EndOfData)
}
