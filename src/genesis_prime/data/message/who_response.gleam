//// Stub: the message is not written yet; every call refuses.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/who_entry.{type WhoEntry}

pub const message_id = 0

pub type WhoResponse {
  WhoResponse(entries: List(WhoEntry), result: Int)
}

pub fn encode(_message: WhoResponse) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(WhoResponse, DecodeError) {
  Error(bit_stream.InvalidText)
}
