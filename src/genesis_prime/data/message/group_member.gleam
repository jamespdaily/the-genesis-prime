//// A stub: the type of `group_member`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/group_character.{type GroupCharacter}

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupMember {
  GroupMember(
    realm_id: Int,
    character_id: Int,
    member_flags: Int,
    details: GroupCharacter,
    /// Open: What does the client use this 32-bit value for? The reader keeps
    /// it at the end of the member and no use was traced.
    group_index: Int,
  )
}
