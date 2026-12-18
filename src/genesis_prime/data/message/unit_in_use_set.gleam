//// Message 0x0755 (unit_in_use_set), server to client: the stub the codec replaces.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0755

/// The body of message 0x0755, its fields in wire order.
pub type UnitInUseSet {
  UnitInUseSet(unit_id: Int, in_use: Int)
}

/// The stub writes nothing.
pub fn encode(_message: UnitInUseSet) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The stub reads nothing.
pub fn decode(_body: BitArray) -> Result(UnitInUseSet, DecodeError) {
  Error(bit_stream.EndOfData)
}
