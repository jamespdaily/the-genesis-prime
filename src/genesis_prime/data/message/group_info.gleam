//// A stub: the type of `group_info`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/group_mark.{type GroupMark}
import genesis_prime/data/message/group_member.{type GroupMember}

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupInfo {
  GroupInfo(
    group_id: Int,
    group_flags: Int,
    max_size: Int,
    /// Open: Which GroupLib loot rule does this 3-bit value select? The reader
    /// keeps it and no handler use was traced.
    loot_rule: Int,
    /// Open: Which GroupLib loot threshold rule does this 3-bit value select?
    /// The reader keeps it and no handler use was traced.
    loot_threshold_rule: Int,
    /// Open: Which GroupLib loot threshold does this 4-bit value select? The
    /// reader keeps it and no handler use was traced.
    loot_threshold: Int,
    /// Open: Which GroupLib harvest rule does this 2-bit value select? The
    /// reader keeps it and no handler use was traced.
    harvest_rule: Int,
    members: List(GroupMember),
    /// Open: Is this the realm id of the group's leader? The reader keeps it
    /// after the members and no use was traced.
    leader_realm_id: Int,
    /// Open: Is this the character id of the group's leader? The reader keeps
    /// it after the members and no use was traced.
    leader_character_id: Int,
    /// Open: What does the client keep this 14-bit realm id for? The reader
    /// keeps it after the leader and no use was traced.
    group_realm_id: Int,
    markers: List(GroupMark),
  )
}
