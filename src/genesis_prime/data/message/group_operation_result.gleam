//// A stub: the type of `group_operation_result`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_action_result.{type GroupActionResult}

pub const message_id = 0x0443

/// The body of message 0x0443, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupOperationResult {
  GroupOperationResult(
    group_id: Int,
    realm_id: Int,
    character_id: Int,
    result: GroupActionResult,
  )
}

pub fn encode(message: GroupOperationResult) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupOperationResult, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
