//// A stub: the type of `group_kick`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x0428

/// The body of message 0x0428, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupKick {
  GroupKick(group_id: Int, realm_id: Int, character_id: Int)
}

pub fn encode(message: GroupKick) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupKick, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
