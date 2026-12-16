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
