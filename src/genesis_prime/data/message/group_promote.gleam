//// A stub: the type of `group_promote`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x0446

/// The body of message 0x0446, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupPromote {
  GroupPromote(group_id: Int, realm_id: Int, character_id: Int)
}

pub fn encode(message: GroupPromote) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupPromote, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
