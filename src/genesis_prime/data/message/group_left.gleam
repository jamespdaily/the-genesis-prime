//// A stub: the type of `group_left`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}

pub const message_id = 0x042D

/// The body of message 0x042D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupLeft {
  GroupLeft(group_id: Int, reason: GroupRemoveReason)
}

pub fn encode(message: GroupLeft) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupLeft, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
