//// A stub: the type of `group_remove`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}

pub const message_id = 0x0450

/// The body of message 0x0450, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupRemove {
  GroupRemove(
    group_id: Int,
    /// Open: What does the client use this 32-bit value for? The reader reads
    /// it and the handler does not use it.
    unread_value: Int,
    realm_id: Int,
    character_id: Int,
    reason: GroupRemoveReason,
  )
}

pub fn encode(message: GroupRemove) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupRemove, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
