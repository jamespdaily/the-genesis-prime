//// STUB: replaced by the module `tools/generate_messages` writes from the schema's
//// message 0x079E, the client's claim of the premium lockbox key.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x079E

pub type PremiumLockboxKeyRequest {
  PremiumLockboxKeyRequest
}

pub fn encode(
  _message: PremiumLockboxKeyRequest,
) -> Result(BitArray, EncodeError) {
  Ok(<<0>>)
}

pub fn decode(_body: BitArray) -> Result(PremiumLockboxKeyRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
