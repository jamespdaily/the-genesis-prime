//// A stub: the type of `group_add`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_member.{type GroupMember}

pub const message_id = 0x0405

/// The body of message 0x0405, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupAdd {
  GroupAdd(
    group_id: Int,
    /// Open: What does the client use this 32-bit value for? The reader reads
    /// it and the handler does not use it.
    unread_value: Int,
    member: GroupMember,
  )
}

pub fn encode(message: GroupAdd) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupAdd, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
