//// The client's message 0x0184 (supply_satchel_move_out), not built yet: its body is not written or read.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/item_place.{type ItemPlace}

/// The message's number.
pub const message_id = 0x0184

/// The body of message 0x0184.
pub type SupplySatchelMoveOut {
  SupplySatchelMoveOut(material_id: Int, count: Int, place: ItemPlace)
}

/// The message as the bytes of its body: none yet.
pub fn encode(_message: SupplySatchelMoveOut) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body: none yet.
pub fn decode(_body: BitArray) -> Result(SupplySatchelMoveOut, DecodeError) {
  Error(bit_stream.EndOfData)
}
