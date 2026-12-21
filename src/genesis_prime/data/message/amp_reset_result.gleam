//// A stub of message 0x0152 (amp_reset_result) that compiles and reads and writes nothing.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0152

pub type AmpResetResult {
  AmpResetResult(set_indices: List(Int), results: List(Int))
}

pub fn encode(_message: AmpResetResult) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(AmpResetResult, DecodeError) {
  Error(bit_stream.EndOfData)
}
