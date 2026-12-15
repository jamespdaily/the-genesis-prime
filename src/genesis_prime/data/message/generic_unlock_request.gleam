//// The client's message 0x0400 (generic_unlock_request), not built yet: its body is not written or read.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/item_place.{type ItemPlace}

/// The message's number.
pub const message_id = 0x0400

/// The body of message 0x0400.
pub type GenericUnlockRequest {
  GenericUnlockRequest(place: ItemPlace)
}

/// The message as the bytes of its body: none yet.
pub fn encode(_message: GenericUnlockRequest) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body: none yet.
pub fn decode(_body: BitArray) -> Result(GenericUnlockRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
