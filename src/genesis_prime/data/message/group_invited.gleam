//// A stub: the type of `group_invited`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_character.{type GroupCharacter}

pub const message_id = 0x041F

/// The body of message 0x041F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupInvited {
  GroupInvited(
    invite_id: Int,
    leader_index: Int,
    inviter_index: Int,
    members: List(GroupCharacter),
  )
}

pub fn encode(message: GroupInvited) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupInvited, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
