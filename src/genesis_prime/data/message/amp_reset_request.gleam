//// A stub of message 0x0151 (amp_reset_request) that compiles and reads and writes nothing.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0151

pub type AmpResetRequest {
  AmpResetRequest(action_set_index: Int, reset_type: Int, id: Int)
}

pub fn encode(_message: AmpResetRequest) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(AmpResetRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
