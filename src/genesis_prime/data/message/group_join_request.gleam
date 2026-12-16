//// A stub: the type of `group_join_request`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_member.{type GroupMember}

pub const message_id = 0x0424

/// The body of message 0x0424, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupJoinRequest {
  GroupJoinRequest(request_token: Int, member: GroupMember)
}

pub fn encode(message: GroupJoinRequest) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupJoinRequest, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
