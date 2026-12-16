//// A stub: the type of `group_invite_result`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_result.{type GroupResult}

pub const message_id = 0x041D

/// The body of message 0x041D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupInviteResult {
  GroupInviteResult(
    /// Open: What does the client use this 64-bit value for? The reader reads
    /// it and the handler does not use it.
    unread_id: Int,
    name: String,
    result: GroupResult,
  )
}

pub fn encode(message: GroupInviteResult) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupInviteResult, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
