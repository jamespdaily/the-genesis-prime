//// The client's message 0x0981 (generic_unlock_list), not built yet: its body is not written or read.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0981

/// The body of message 0x0981.
pub type GenericUnlockList {
  GenericUnlockList(entry_ids: List(Int))
}

/// The message as the bytes of its body: none yet.
pub fn encode(_message: GenericUnlockList) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body: none yet.
pub fn decode(_body: BitArray) -> Result(GenericUnlockList, DecodeError) {
  Error(bit_stream.EndOfData)
}
