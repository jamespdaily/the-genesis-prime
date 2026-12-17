//// Stub: the message is not written yet; every call refuses.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/who_term.{type WhoTerm}

pub const message_id = 0

pub type WhoRequest {
  WhoRequest(terms: List(WhoTerm), group_values: List(Int))
}

pub fn encode(_message: WhoRequest) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(WhoRequest, DecodeError) {
  Error(bit_stream.InvalidText)
}
