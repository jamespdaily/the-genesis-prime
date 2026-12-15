//// The client's message 0x012A (supply_satchel_move_in), not built yet: its body is not written or read.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x012A

/// The body of message 0x012A.
pub type SupplySatchelMoveIn {
  SupplySatchelMoveIn(item_guid: Int, count: Int)
}

/// The message as the bytes of its body: none yet.
pub fn encode(_message: SupplySatchelMoveIn) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body: none yet.
pub fn decode(_body: BitArray) -> Result(SupplySatchelMoveIn, DecodeError) {
  Error(bit_stream.EndOfData)
}
