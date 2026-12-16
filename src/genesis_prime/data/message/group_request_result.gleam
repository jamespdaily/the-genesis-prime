//// A stub: the type of `group_request_result`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_result.{type GroupResult}

pub const message_id = 0x0456

/// The body of message 0x0456, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupRequestResult {
  GroupRequestResult(
    /// Open: What does the client use this 64-bit value for? The reader reads
    /// it and the handler does not use it.
    unread_id: Int,
    name: String,
    result: GroupResult,
    is_join: Int,
  )
}

pub fn encode(message: GroupRequestResult) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupRequestResult, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
