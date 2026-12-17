//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a group as the client reads it when it
//// joins: the group id, the flags word (bit 0 picks the player's slot for the
//// group), the number of members, the largest size a group may have, four rule
//// values, the members, the leader's identity, a realm id and the raid
//// markers. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `0x140082950` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/group_mark.{type GroupMark}
import genesis_prime/data/message/group_member.{type GroupMember}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupInfo {
  GroupInfo(
    group_id: Int,
    /// Open: Which bits of this flags word besides bit 0 does the client use?
    /// Bit 0 is read by the handler 0x140602320: with it clear, or with no
    /// current group, the group becomes the player's current group and
    /// Group_Join is raised; with it set and a current group, the group takes
    /// the second slot and Group_Join is not raised. The setter 0x14079eb30
    /// keeps the whole word and no other bit was traced.
    group_flags: Int,
    max_size: Int,
    /// Open: Which loot mode does this 3-bit value select? The handler
    /// 0x140602320 keeps it at +0x28 of the group object (saved C line 107),
    /// and GroupLib.GetLootRules 0x140744210 gives +0x28 back as eNormalRule
    /// (saved C lines 54 and 60), so it is the normal rule; the table of loot
    /// mode numbers was not read against it. GroupLib.SetLootRules 0x140743ff0
    /// sends four script values for message 0x42E in the order normal rule,
    /// threshold rule, threshold quality and harvest rule, which is the order
    /// of these four fields and of the slots +0x28, +0x2c, +0x30 and +0x34 of
    /// the group object.
    loot_rule: Int,
    /// Open: Is this the threshold rule (eThresholdRule), and which loot mode
    /// does it select? The handler 0x140602320 keeps it at +0x2c of the group
    /// object (saved C line 108). GroupLib.SetLootRules 0x140743ff0 sends four
    /// script values for message 0x42E in the order normal rule, threshold
    /// rule, threshold quality and harvest rule, which is the order of these
    /// four fields and of the slots +0x28, +0x2c, +0x30 and +0x34 of the group
    /// object. The saved C of GroupLib.GetLootRules 0x140744210 drops the
    /// arguments of its other three keys, so the slot of eThresholdRule is read
    /// from its instructions to settle this.
    loot_threshold_rule: Int,
    /// Open: Is this the threshold quality (eThresholdQuality), and which item
    /// quality does it select? The handler 0x140602320 keeps it at +0x30 of the
    /// group object (saved C line 109). GroupLib.SetLootRules 0x140743ff0 sends
    /// four script values for message 0x42E in the order normal rule, threshold
    /// rule, threshold quality and harvest rule, which is the order of these
    /// four fields and of the slots +0x28, +0x2c, +0x30 and +0x34 of the group
    /// object. The slot of eThresholdQuality in GroupLib.GetLootRules
    /// 0x140744210 settles this.
    loot_threshold: Int,
    /// Open: Is this the harvest rule (eHarvestRule), and which harvest mode
    /// does it select? The handler 0x140602320 keeps it at +0x34 of the group
    /// object (saved C line 110). GroupLib.SetLootRules 0x140743ff0 sends four
    /// script values for message 0x42E in the order normal rule, threshold
    /// rule, threshold quality and harvest rule, which is the order of these
    /// four fields and of the slots +0x28, +0x2c, +0x30 and +0x34 of the group
    /// object. The slot of eHarvestRule in GroupLib.GetLootRules 0x140744210
    /// settles this.
    harvest_rule: Int,
    members: List(GroupMember),
    /// Open: Is this the realm id of the group's leader? The handler
    /// 0x140602320 copies it to +0x10 of the group object (saved C line 104).
    /// The function 0x140742510, which has the shape of GroupLib.AmILeader,
    /// compares the identity at +0x10 and +0x18 with the member at the player's
    /// own index, so the pair is the leader; the registration of that
    /// function's Lua name was not read.
    leader_realm_id: Int,
    /// Open: Is this the character id of the group's leader? The handler
    /// 0x140602320 copies it to +0x18 of the group object (saved C line 106).
    /// The function 0x140742510, which has the shape of GroupLib.AmILeader,
    /// compares the identity at +0x10 and +0x18 with the member at the player's
    /// own index, so the pair is the leader; the registration of that
    /// function's Lua name was not read.
    leader_character_id: Int,
    /// Open: What does the client keep this 14-bit realm id for? The handler
    /// 0x140602320 keeps it at +0x20 of the group object (saved C line 111) and
    /// no reader of that slot was found among the functions that read the
    /// current group.
    group_realm_id: Int,
    markers: List(GroupMark),
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GroupInfo) -> Writer {
  writer
  |> bit_stream.write_unsigned("group_id", record.group_id, 64)
  |> bit_stream.write_unsigned("group_flags", record.group_flags, 32)
  |> bit_stream.write_length("member_count", record.members, 32)
  |> bit_stream.write_unsigned("max_size", record.max_size, 32)
  |> bit_stream.write_unsigned("loot_rule", record.loot_rule, 3)
  |> bit_stream.write_unsigned(
    "loot_threshold_rule",
    record.loot_threshold_rule,
    3,
  )
  |> bit_stream.write_unsigned("loot_threshold", record.loot_threshold, 4)
  |> bit_stream.write_unsigned("harvest_rule", record.harvest_rule, 2)
  |> bit_stream.write_array_like(
    "members",
    record.members,
    record.members,
    group_member.write,
  )
  |> bit_stream.write_unsigned("leader_realm_id", record.leader_realm_id, 14)
  |> bit_stream.write_unsigned(
    "leader_character_id",
    record.leader_character_id,
    64,
  )
  |> bit_stream.write_unsigned("group_realm_id", record.group_realm_id, 14)
  |> bit_stream.write_array("markers", record.markers, 32, group_mark.write)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GroupInfo, Reader), DecodeError) {
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(group_flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(member_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(max_size, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(loot_rule, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(loot_threshold_rule, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    3,
  ))
  use #(loot_threshold, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    4,
  ))
  use #(harvest_rule, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(members, reader) <- result.try(bit_stream.read_array_counted(
    reader,
    member_count,
    group_member.read,
  ))
  use #(leader_realm_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(leader_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(group_realm_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(markers, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    group_mark.read,
  ))
  Ok(#(
    GroupInfo(
      group_id:,
      group_flags:,
      max_size:,
      loot_rule:,
      loot_threshold_rule:,
      loot_threshold:,
      harvest_rule:,
      members:,
      leader_realm_id:,
      leader_character_id:,
      group_realm_id:,
      markers:,
    ),
    reader,
  ))
}
