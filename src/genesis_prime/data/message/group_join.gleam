//// A stub: the type of `group_join`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_info.{type GroupInfo}

pub const message_id = 0x0427

/// The body of message 0x0427, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupJoin {
  GroupJoin(
    /// Open: Whose identity is this? The reader reads a realm id and a
    /// character id before the group and the handler's use of them was not
    /// traced.
    realm_id: Int,
    /// Open: Whose identity is this? The reader reads a realm id and a
    /// character id before the group and the handler's use of them was not
    /// traced.
    character_id: Int,
    group: GroupInfo,
  )
}

pub fn encode(message: GroupJoin) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupJoin, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
