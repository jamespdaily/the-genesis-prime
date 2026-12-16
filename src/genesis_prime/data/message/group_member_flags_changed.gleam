//// A stub: the type of `group_member_flags_changed`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x0437

/// The body of message 0x0437, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupMemberFlagsChanged {
  GroupMemberFlagsChanged(
    group_id: Int,
    member_index: Int,
    realm_id: Int,
    character_id: Int,
    member_flags: Int,
    from_promotion: Int,
  )
}

pub fn encode(
  message: GroupMemberFlagsChanged,
) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupMemberFlagsChanged, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
