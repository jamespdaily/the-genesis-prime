//// The client's group messages against the client's own readers and writers. Expected values
//// come from these places.
//// - The eleven server messages (0x41F, 0x41D, 0x424, 0x456, 0x427, 0x405, 0x450, 0x42D, 0x447,
////   0x443, 0x437) have a `vector.opcode.0x...body` record each: the client's own reader, run
////   through `scripts/client_oracle.py`, took the bytes whole and read as many bits as the
////   record says. The values the bytes hold are the record's statement; the record's key and
////   the `opcode.0x...` record name each reader (`0x140084390`, `0x1400845c0`, `0x1400843f0`,
////   `0x140084640`, `0x1400844f0`, `0x140083710`, `0x140083790`, `0x140084570`, `0x140083ac0`,
////   `0x1400850c0`, `0x1400838c0`; the member `0x1400828a0`, the member's details `0x140082420`,
////   the group `0x140082950`).
//// - 0x466 and 0x469 have a `vector.opcode.0x...body` record each as well (readers
////   `0x140083d30` and `0x140084030`, named by `opcode.0x466` and `opcode.0x469`). The order of
////   the two 32-bit lists of 0x469 the reader cannot tell: the zones are first and the flags
////   second by `opcode.0x469` and `0x140426bc0`.
//// - The seven messages the client sends have no reader, so the bodies below are the widths of
////   the client's writers in their order (`message_support.packed`) and owe nothing to the codec
////   under test: 0x416 and 0x422 (two wide texts), 0x41A (`0x1400847b0`: a 64-bit invite id, one
////   bit, a 32-bit roles word), 0x42B (`0x140082c10`: a 64-bit group id, one bit), 0x428 and
////   0x446 (`0x140083320`: a 64-bit group id, a 14-bit realm, a 64-bit character id), 0x453
////   (`0x140084a10`: a 64-bit value, one bit, a wide text, one bit).
//// - `lua.GroupLib.Result` and `lua.GroupLib.RemoveReason`: the names and numbers the client
////   registers (`0x140744d60`); `GroupDisplay.ktGroupLeftResultStrings` lists the six reasons a
////   Group_Left shows text for.

import genesis_prime/data/message/float32
import genesis_prime/data/message/group_action_result
import genesis_prime/data/message/group_add.{GroupAdd}
import genesis_prime/data/message/group_character.{
  type GroupCharacter, GroupCharacter,
}
import genesis_prime/data/message/group_character_entry.{GroupCharacterEntry}
import genesis_prime/data/message/group_identity.{GroupIdentity}
import genesis_prime/data/message/group_info.{GroupInfo}
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/data/message/group_invite_response.{GroupInviteResponse}
import genesis_prime/data/message/group_invite_result.{GroupInviteResult}
import genesis_prime/data/message/group_invited.{GroupInvited}
import genesis_prime/data/message/group_join.{GroupJoin}
import genesis_prime/data/message/group_join_request.{GroupJoinRequest}
import genesis_prime/data/message/group_kick.{GroupKick}
import genesis_prime/data/message/group_leave.{GroupLeave}
import genesis_prime/data/message/group_left.{GroupLeft}
import genesis_prime/data/message/group_mark.{GroupMark}
import genesis_prime/data/message/group_member.{type GroupMember, GroupMember}
import genesis_prime/data/message/group_member_flags_changed.{
  GroupMemberFlagsChanged,
}
import genesis_prime/data/message/group_member_positions.{
  type GroupMemberPositions, GroupMemberPositions,
}
import genesis_prime/data/message/group_member_promoted.{GroupMemberPromoted}
import genesis_prime/data/message/group_member_stats.{GroupMemberStats}
import genesis_prime/data/message/group_operation_result.{GroupOperationResult}
import genesis_prime/data/message/group_place.{GroupPlace}
import genesis_prime/data/message/group_position.{GroupPosition}
import genesis_prime/data/message/group_promote.{GroupPromote}
import genesis_prime/data/message/group_remove.{GroupRemove}
import genesis_prime/data/message/group_remove_reason.{
  Disband, Disconnected, Kicked, Left, Other, RemovedByServer,
  RemovedByServerForPvpFlag, VoteKicked,
}
import genesis_prime/data/message/group_request_answer.{GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{GroupRequestJoin}
import genesis_prime/data/message/group_request_result.{GroupRequestResult}
import genesis_prime/data/message/group_result
import genesis_prime/data/message/group_stat.{GroupStat}
import genesis_prime/data/message/half_float
import genesis_prime/data/message/unit_group_changed.{UnitGroupChanged}
import gleam/int
import gleam/list
import gleam/string
import support/fact_file
import support/message_support
import tools/owned_test

fn text_bits(text text: String) -> List(#(Int, Int)) {
  message_support.wide_text_bits(units: message_support.basic_units(text))
}

/// The member details the vectors carry: every value its own number, so a codec that swaps two
/// fields fails.
fn character(name name: String) -> GroupCharacter {
  GroupCharacter(
    name:,
    faction_id: 166,
    race_id: 1,
    class_id: 2,
    sex: 1,
    level: 50,
    effective_level: 50,
    path: 2,
    unnamed_bits: 0x155,
    member_id: 9,
    stat_1: GroupStat(value_16: 100, value_8: 1),
    stat_2: GroupStat(value_16: 101, value_8: 2),
    stat_3: GroupStat(value_16: 102, value_8: 3),
    stat_4: GroupStat(value_16: 103, value_8: 4),
    stat_5: GroupStat(value_16: 104, value_8: 5),
    mentoring_realm_id: 7,
    mentoring_character_id: 0x1122334455,
    unnamed_value_a: 0xabcd,
    word_1: 1,
    word_2: 2,
    word_3: 3,
    word_4: 4,
    word_5: 5,
    word_6: 6,
    word_7: 7,
    word_8: 8,
    word_9: 9,
    word_10: 10,
    word_11: 11,
    word_12: 12,
    place: GroupPlace(realm_id: 3, zone_id: 4, map_id: 5, phase_id: 6),
    unnamed_flag: 1,
    unnamed_value_b: 7,
    unnamed_value_c: 8,
    entries: [GroupCharacterEntry(value_15: 11, value_16: 12)],
  )
}

fn member(
  realm_id realm_id: Int,
  character_id character_id: Int,
  member_flags member_flags: Int,
  name name: String,
  group_index group_index: Int,
) -> GroupMember {
  GroupMember(
    realm_id:,
    character_id:,
    member_flags:,
    details: character(name:),
    group_index:,
  )
}

fn aria() -> GroupMember {
  member(
    realm_id: 7,
    character_id: 0x1122334455,
    member_flags: 0x2f,
    name: "Aria",
    group_index: 0,
  )
}

fn bo() -> GroupMember {
  member(
    realm_id: 7,
    character_id: 0x99,
    member_flags: 4,
    name: "Bo",
    group_index: 1,
  )
}

pub fn group_codec_invite_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // The writer 0x14007e4b0 writes the name and then the realm name, each a wide text.
  let body =
    message_support.packed(
      list.flatten([text_bits("Zed Qu"), text_bits("Aurin")]),
    )
  message_support.assert_codec(
    name: "0x416 with a realm",
    body:,
    value: GroupInvite(name: "Zed Qu", realm_name: "Aurin"),
    encode: group_invite.encode,
    decode: group_invite.decode,
  )
  // The player's own realm is an empty realm text.
  message_support.assert_codec(
    name: "0x416 with no realm",
    body: message_support.packed(
      list.flatten([text_bits("Zed Qu"), text_bits("")]),
    ),
    value: GroupInvite(name: "Zed Qu", realm_name: ""),
    encode: group_invite.encode,
    decode: group_invite.decode,
  )
  let assert Ok(statement) = fact_file.statement(record: "opcode.0x416")
    as "the fact file has opcode.0x416"
  assert string.contains(statement, "only when the name is not empty")
    as "opcode.0x416: the client sends no invite with an empty name, so the codec has no rule for one"
}

pub fn group_codec_join_request_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_codec(
    name: "0x422 with a realm",
    body: message_support.packed(
      list.flatten([text_bits("Zed Qu"), text_bits("Aurin")]),
    ),
    value: GroupRequestJoin(name: "Zed Qu", realm_name: "Aurin"),
    encode: group_request_join.encode,
    decode: group_request_join.decode,
  )
  message_support.assert_codec(
    name: "0x422 with no realm",
    body: message_support.packed(
      list.flatten([text_bits("Zed Qu"), text_bits("")]),
    ),
    value: GroupRequestJoin(name: "Zed Qu", realm_name: ""),
    encode: group_request_join.encode,
    decode: group_request_join.decode,
  )
  let assert Ok(statement) = fact_file.statement(record: "opcode.0x422")
    as "the fact file has opcode.0x422"
  assert string.contains(statement, "the same layout as 0x416")
    as "opcode.0x422: the layout is 0x416's"
}

pub fn group_codec_server_messages_vector_test() -> Nil {
  use <- owned_test.run(60_000)
  let group_id = 0xABCDEF
  message_support.assert_vector(
    name: "vector.opcode.0x41f.body",
    body: <<
      0x34, 0x12, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x08, 0x41, 0x00, 0x72,
      0x00, 0x69, 0x00, 0x61, 0x00, 0xa6, 0x40, 0x00, 0x20, 0x00, 0x24, 0x93,
      0xa9, 0x2a, 0x40, 0x02, 0x00, 0x19, 0x40, 0x40, 0x19, 0x80, 0x80, 0x19,
      0xc0, 0xc0, 0x19, 0x00, 0x01, 0x1a, 0x40, 0xc1, 0x01, 0x50, 0x45, 0x34,
      0x23, 0x12, 0x01, 0x00, 0x00, 0xd0, 0xbc, 0x0a, 0x00, 0x10, 0x00, 0x20,
      0x00, 0x30, 0x00, 0x40, 0x00, 0x50, 0x00, 0x60, 0x00, 0x70, 0x00, 0x80,
      0x00, 0x90, 0x00, 0xa0, 0x00, 0xb0, 0x00, 0xc0, 0x00, 0x30, 0x00, 0x10,
      0x00, 0x0a, 0x00, 0x00, 0x00, 0x0c, 0x00, 0x00, 0x00, 0x1e, 0x00, 0x00,
      0x00, 0x20, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x2c, 0x00, 0x18,
      0x00, 0x00,
    >>,
    value: GroupInvited(
      invite_id: 0x1234,
      leader_index: 0,
      inviter_index: 0,
      members: [character(name: "Aria")],
    ),
    encode: group_invited.encode,
    decode: group_invited.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x41d.body",
    body: <<
      0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x42, 0x00, 0x6f,
      0x00, 0x0b,
    >>,
    value: GroupInviteResult(
      word_id: 5,
      name: "Bo",
      result: group_result.InvitedYou,
    ),
    encode: group_invite_result.encode,
    decode: group_invite_result.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x424.body",
    body: <<
      0x77, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x07, 0x40, 0x26, 0x00,
      0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x81, 0x10,
      0xc0, 0x1b, 0x80, 0x29, 0x10, 0x00, 0x08, 0x00, 0xc9, 0x64, 0xaa, 0x0a,
      0x90, 0x00, 0x40, 0x06, 0x10, 0x50, 0x06, 0x20, 0x60, 0x06, 0x30, 0x70,
      0x06, 0x40, 0x80, 0x06, 0x50, 0x70, 0x00, 0x54, 0x11, 0xcd, 0x88, 0x44,
      0x00, 0x00, 0x00, 0x34, 0xaf, 0x02, 0x00, 0x04, 0x00, 0x08, 0x00, 0x0c,
      0x00, 0x10, 0x00, 0x14, 0x00, 0x18, 0x00, 0x1c, 0x00, 0x20, 0x00, 0x24,
      0x00, 0x28, 0x00, 0x2c, 0x00, 0x30, 0x00, 0x0c, 0x00, 0x04, 0x80, 0x02,
      0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x80, 0x07, 0x00, 0x00, 0x00, 0x08,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x0b, 0x00, 0x06, 0x80, 0x00,
      0x00, 0x00, 0x00,
    >>,
    value: GroupJoinRequest(request_token: 0x77, member: bo()),
    encode: group_join_request.encode,
    decode: group_join_request.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x456.body",
    body: <<
      0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x42, 0x00, 0x6f,
      0x00, 0x34,
    >>,
    value: GroupRequestResult(
      word_id: 5,
      name: "Bo",
      result: group_result.SentToLeader,
      is_join: 1,
    ),
    encode: group_request_result.encode,
    decode: group_request_result.decode,
  )
  // The group's largest size is the 32-bit value after the member count (0x140082950, kept by
  // 0x14079eb90 and given back by GroupLib.GetGroupMaxSize 0x1407425c0): the vector carries 5.
  message_support.assert_vector(
    name: "vector.opcode.0x427.body",
    body: <<
      0x07, 0x40, 0x26, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xc0, 0x7b, 0xf3,
      0x2a, 0x00, 0x00, 0x00, 0x00, 0x40, 0x01, 0x00, 0x00, 0x80, 0x00, 0x00,
      0x00, 0x40, 0x01, 0x00, 0x00, 0x40, 0x34, 0x1d, 0x00, 0x55, 0x44, 0x33,
      0x22, 0x11, 0x00, 0x00, 0x00, 0x2f, 0x00, 0x00, 0x00, 0x08, 0x41, 0x00,
      0x72, 0x00, 0x69, 0x00, 0x61, 0x00, 0xa6, 0x40, 0x00, 0x20, 0x00, 0x24,
      0x93, 0xa9, 0x2a, 0x40, 0x02, 0x00, 0x19, 0x40, 0x40, 0x19, 0x80, 0x80,
      0x19, 0xc0, 0xc0, 0x19, 0x00, 0x01, 0x1a, 0x40, 0xc1, 0x01, 0x50, 0x45,
      0x34, 0x23, 0x12, 0x01, 0x00, 0x00, 0xd0, 0xbc, 0x0a, 0x00, 0x10, 0x00,
      0x20, 0x00, 0x30, 0x00, 0x40, 0x00, 0x50, 0x00, 0x60, 0x00, 0x70, 0x00,
      0x80, 0x00, 0x90, 0x00, 0xa0, 0x00, 0xb0, 0x00, 0xc0, 0x00, 0x30, 0x00,
      0x10, 0x00, 0x0a, 0x00, 0x00, 0x00, 0x0c, 0x00, 0x00, 0x00, 0x1e, 0x00,
      0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x2c, 0x00,
      0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0e, 0x80, 0x4c, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x21, 0x80, 0x37,
      0x00, 0x53, 0x20, 0x00, 0x10, 0x00, 0x92, 0xc9, 0x54, 0x15, 0x20, 0x01,
      0x80, 0x0c, 0x20, 0xa0, 0x0c, 0x40, 0xc0, 0x0c, 0x60, 0xe0, 0x0c, 0x80,
      0x00, 0x0d, 0xa0, 0xe0, 0x00, 0xa8, 0x22, 0x9a, 0x11, 0x89, 0x00, 0x00,
      0x00, 0x68, 0x5e, 0x05, 0x00, 0x08, 0x00, 0x10, 0x00, 0x18, 0x00, 0x20,
      0x00, 0x28, 0x00, 0x30, 0x00, 0x38, 0x00, 0x40, 0x00, 0x48, 0x00, 0x50,
      0x00, 0x58, 0x00, 0x60, 0x00, 0x18, 0x00, 0x08, 0x00, 0x05, 0x00, 0x00,
      0x00, 0x06, 0x00, 0x00, 0x00, 0x0f, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00,
      0x00, 0x02, 0x00, 0x00, 0x00, 0x16, 0x00, 0x0c, 0x00, 0x01, 0x00, 0x00,
      0x00, 0x07, 0x40, 0x15, 0xd1, 0x8c, 0x48, 0x04, 0x00, 0x00, 0xc0, 0x01,
      0x10, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x50, 0x05, 0x00, 0x00,
      0x00,
    >>,
    value: GroupJoin(
      realm_id: 7,
      character_id: 0x99,
      group: GroupInfo(
        group_id:,
        group_flags: 5,
        max_size: 5,
        loot_rule: 1,
        loot_threshold_rule: 2,
        loot_threshold: 3,
        harvest_rule: 1,
        members: [aria(), bo()],
        leader_realm_id: 7,
        leader_character_id: 0x1122334455,
        group_realm_id: 7,
        markers: [GroupMark(marker_id: 1, unit_id: 0x55)],
      ),
    ),
    encode: group_join.encode,
    decode: group_join.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x405.body",
    body: <<
      0xef, 0xcd, 0xab, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      0x07, 0x40, 0x26, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00,
      0x00, 0x00, 0x81, 0x10, 0xc0, 0x1b, 0x80, 0x29, 0x10, 0x00, 0x08, 0x00,
      0xc9, 0x64, 0xaa, 0x0a, 0x90, 0x00, 0x40, 0x06, 0x10, 0x50, 0x06, 0x20,
      0x60, 0x06, 0x30, 0x70, 0x06, 0x40, 0x80, 0x06, 0x50, 0x70, 0x00, 0x54,
      0x11, 0xcd, 0x88, 0x44, 0x00, 0x00, 0x00, 0x34, 0xaf, 0x02, 0x00, 0x04,
      0x00, 0x08, 0x00, 0x0c, 0x00, 0x10, 0x00, 0x14, 0x00, 0x18, 0x00, 0x1c,
      0x00, 0x20, 0x00, 0x24, 0x00, 0x28, 0x00, 0x2c, 0x00, 0x30, 0x00, 0x0c,
      0x00, 0x04, 0x80, 0x02, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x80, 0x07,
      0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x0b,
      0x00, 0x06, 0x80, 0x00, 0x00, 0x00, 0x00,
    >>,
    value: GroupAdd(group_id:, word_value: 0, member: bo()),
    encode: group_add.encode,
    decode: group_add.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x450.body",
    body: <<
      0xef, 0xcd, 0xab, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      0x07, 0x40, 0x26, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00,
    >>,
    value: GroupRemove(
      group_id:,
      word_value: 0,
      realm_id: 7,
      character_id: 0x99,
      reason: Kicked,
    ),
    encode: group_remove.encode,
    decode: group_remove.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x42d.body",
    body: <<0xef, 0xcd, 0xab, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03>>,
    value: GroupLeft(group_id:, reason: Left),
    encode: group_left.encode,
    decode: group_left.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x447.body",
    body: <<
      0xef, 0xcd, 0xab, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
      0x07, 0x40, 0x26, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    >>,
    value: GroupMemberPromoted(
      group_id:,
      word_value: 1,
      realm_id: 7,
      character_id: 0x99,
    ),
    encode: group_member_promoted.encode,
    decode: group_member_promoted.decode,
  )
  // The result is 6 bits wide: Eldan's field is 32, the client's reader (0x1400850c0) reads 6.
  message_support.assert_vector(
    name: "vector.opcode.0x443.body",
    body: <<
      0xef, 0xcd, 0xab, 0x00, 0x00, 0x00, 0x00, 0x00, 0x07, 0x40, 0x26, 0x00,
      0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x01,
    >>,
    value: GroupOperationResult(
      group_id:,
      realm_id: 7,
      character_id: 0x99,
      result: group_action_result.KickSuccess,
    ),
    encode: group_operation_result.encode,
    decode: group_operation_result.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x437.body",
    body: <<
      0xef, 0xcd, 0xab, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
      0x07, 0x40, 0x26, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xc0, 0x0b, 0x00,
      0x00, 0x40,
    >>,
    value: GroupMemberFlagsChanged(
      group_id:,
      member_index: 1,
      realm_id: 7,
      character_id: 0x99,
      member_flags: 0x2f,
      from_promotion: 1,
    ),
    encode: group_member_flags_changed.encode,
    decode: group_member_flags_changed.decode,
  )
  // 0x437 carries the whole 32-bit flags word, and the trailing bit is 0 or 1.
  list.each([0, 1], fn(bit) {
    message_support.assert_codec(
      name: "0x437 with every flag bit set and the trailing bit "
        <> int.to_string(bit),
      body: message_support.packed([
        #(64, group_id),
        #(32, 3),
        #(14, 7),
        #(64, 0x99),
        #(32, 0xFFFFFFFF),
        #(1, bit),
      ]),
      value: GroupMemberFlagsChanged(
        group_id:,
        member_index: 3,
        realm_id: 7,
        character_id: 0x99,
        member_flags: 0xFFFFFFFF,
        from_promotion: bit,
      ),
      encode: group_member_flags_changed.encode,
      decode: group_member_flags_changed.decode,
    )
  })
}

pub fn group_codec_client_answers_vector_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x41A: the invite id of the 0x41F, the answer bit, the roles word the add-on gave.
  list.each([#(1, "accept", 0x03), #(0, "decline", 0)], fn(row) {
    let #(bit, what, roles) = row
    message_support.assert_codec(
      name: "0x41a " <> what,
      body: message_support.packed([#(64, 0x1234), #(1, bit), #(32, roles)]),
      value: GroupInviteResponse(invite_id: 0x1234, accepted: bit, roles:),
      encode: group_invite_response.encode,
      decode: group_invite_response.decode,
    )
  })
  // 0x42B: the group id, then 1 for GroupLib.DisbandGroup and 0 for GroupLib.LeaveGroup.
  list.each([#(1, "disband"), #(0, "leave")], fn(row) {
    let #(bit, what) = row
    message_support.assert_codec(
      name: "0x42b " <> what,
      body: message_support.packed([#(64, 0xABCDEF), #(1, bit)]),
      value: GroupLeave(group_id: 0xABCDEF, disband: bit),
      encode: group_leave.encode,
      decode: group_leave.decode,
    )
  })
  // 0x428 and 0x446 write the same three values: the group id and the member's identity.
  let identity = [#(64, 0xABCDEF), #(14, 7), #(64, 0x99)]
  message_support.assert_codec(
    name: "0x428",
    body: message_support.packed(identity),
    value: GroupKick(group_id: 0xABCDEF, realm_id: 7, character_id: 0x99),
    encode: group_kick.encode,
    decode: group_kick.decode,
  )
  message_support.assert_codec(
    name: "0x446",
    body: message_support.packed(identity),
    value: GroupPromote(group_id: 0xABCDEF, realm_id: 7, character_id: 0x99),
    encode: group_promote.encode,
    decode: group_promote.decode,
  )
  // 0x453: the token of the 0x424, the answer bit, the requester's name, one more bit.
  list.each([#(1, "accept"), #(0, "decline")], fn(row) {
    let #(bit, what) = row
    list.each([0, 1], fn(last) {
      message_support.assert_codec(
        name: "0x453 " <> what <> " with the last bit " <> int.to_string(last),
        body: message_support.packed(
          list.flatten([[#(64, 0x77), #(1, bit)], text_bits("Bo"), [#(1, last)]]),
        ),
        value: GroupRequestAnswer(
          request_token: 0x77,
          accepted: bit,
          requester_name: "Bo",
          answers_request: last,
        ),
        encode: group_request_answer.encode,
        decode: group_request_answer.decode,
      )
    })
  })
}

pub fn group_codec_result_values_test() -> Nil {
  use <- owned_test.run(30_000)
  // One row per value of GroupLib.Result: its number, the name the fact record gives it, the
  // codec's value. The number 4 has no name.
  let rows = [
    #(0, "Sent", group_result.Sent),
    #(1, "Declined", group_result.Declined),
    #(2, "Accepted", group_result.Accepted),
    #(3, "NoPermissions", group_result.NoPermissions),
    #(5, "PlayerNotFound", group_result.PlayerNotFound),
    #(6, "Grouped", group_result.Grouped),
    #(7, "Pending", group_result.Pending),
    #(8, "ExpiredInviter", group_result.ExpiredInviter),
    #(9, "IsInvited", group_result.IsInvited),
    #(10, "ExpiredInvitee", group_result.ExpiredInvitee),
    #(11, "InvitedYou", group_result.InvitedYou),
    #(12, "RealmNotFound", group_result.RealmNotFound),
    #(13, "Full", group_result.Full),
    #(14, "RoleFull", group_result.RoleFull),
    #(15, "NoInvitingSelf", group_result.NoInvitingSelf),
    #(16, "ServerControlled", group_result.ServerControlled),
    #(17, "GroupNotFound", group_result.GroupNotFound),
    #(18, "NotAcceptingRequests", group_result.NotAcceptingRequests),
    #(19, "Busy", group_result.Busy),
    #(20, "SentToLeader", group_result.SentToLeader),
    #(21, "LeaderOffline", group_result.LeaderOffline),
    #(22, "WrongFaction", group_result.WrongFaction),
    #(23, "PrivilegeRestricted", group_result.PrivilegeRestricted),
    #(24, "PvPFlagRestriction", group_result.PvpFlagRestriction),
  ]
  let assert Ok(statement) = fact_file.statement(record: "lua.GroupLib.Result")
    as "the fact file has lua.GroupLib.Result"
  list.each(rows, fn(row) {
    let #(number, name, value) = row
    assert string.contains(statement, name <> " " <> int.to_string(number))
      as {
        name
        <> ": the client's table gives it the number "
        <> int.to_string(number)
      }
    assert group_result.from_value(number) == value
      as { name <> ": the number is the named result" }
    assert group_result.to_value(value) == number
      as { name <> ": the result is written as its number" }
    // Both messages that carry a result take every named value in their 5 bits.
    message_support.assert_codec(
      name: "0x41d with " <> name,
      body: message_support.packed(
        list.flatten([[#(64, 5)], text_bits("Bo"), [#(5, number)]]),
      ),
      value: GroupInviteResult(word_id: 5, name: "Bo", result: value),
      encode: group_invite_result.encode,
      decode: group_invite_result.decode,
    )
    message_support.assert_codec(
      name: "0x456 with " <> name,
      body: message_support.packed(
        list.flatten([[#(64, 5)], text_bits("Bo"), [#(5, number), #(1, 0)]]),
      ),
      value: GroupRequestResult(
        word_id: 5,
        name: "Bo",
        result: value,
        is_join: 0,
      ),
      encode: group_request_result.encode,
      decode: group_request_result.decode,
    )
  })
  // The number 4 has no name, and the 5-bit field holds up to 31: such a value is kept as it was
  // read and written back as it was.
  assert string.contains(statement, "the number 4 has no name")
    as "the client's table names no result 4"
  list.each([4, 25, 31], fn(number) {
    assert group_result.from_value(number) == group_result.Other(number)
      as { "the number " <> int.to_string(number) <> " has no name" }
    assert group_result.to_value(group_result.Other(number)) == number
      as {
        "the number " <> int.to_string(number) <> " is written as it was read"
      }
  })
}

pub fn group_codec_remove_reasons_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = [
    #(1, "Kicked", Kicked),
    #(2, "Disconnected", Disconnected),
    #(3, "Left", Left),
    #(4, "Disband", Disband),
    #(5, "RemovedByServer", RemovedByServer),
    #(6, "VoteKicked", VoteKicked),
    #(9, "RemovedByServerForPvPFlag", RemovedByServerForPvpFlag),
  ]
  let assert Ok(statement) =
    fact_file.statement(record: "lua.GroupLib.RemoveReason")
    as "the fact file has lua.GroupLib.RemoveReason"
  list.each(rows, fn(row) {
    let #(number, name, value) = row
    assert string.contains(statement, name <> " " <> int.to_string(number))
      as {
        name
        <> ": the client's table gives it the number "
        <> int.to_string(number)
      }
    assert group_remove_reason.from_value(number) == value
      as { name <> ": the number is the named reason" }
    assert group_remove_reason.to_value(value) == number
      as { name <> ": the reason is written as its number" }
    // Group_Remove (0x450) and Group_Left (0x42d) carry the reason in 4 bits.
    message_support.assert_codec(
      name: "0x450 with " <> name,
      body: message_support.packed([
        #(64, 0xABCDEF),
        #(32, 0),
        #(14, 7),
        #(64, 0x99),
        #(4, number),
      ]),
      value: GroupRemove(
        group_id: 0xABCDEF,
        word_value: 0,
        realm_id: 7,
        character_id: 0x99,
        reason: value,
      ),
      encode: group_remove.encode,
      decode: group_remove.decode,
    )
    message_support.assert_codec(
      name: "0x42d with " <> name,
      body: message_support.packed([#(64, 0xABCDEF), #(4, number)]),
      value: GroupLeft(group_id: 0xABCDEF, reason: value),
      encode: group_left.encode,
      decode: group_left.decode,
    )
  })
  assert group_remove_reason.from_value(0) == Other(0)
    && group_remove_reason.from_value(7) == Other(7)
    as "the numbers the client does not name are kept as they were read"
  // The group frame has text for six reasons in a Group_Left and none for Disconnected: the
  // server never sends that reason in a Group_Left.
  let assert Ok(table) =
    fact_file.statement(record: "GroupDisplay.ktGroupLeftResultStrings")
    as "the fact file has GroupDisplay.ktGroupLeftResultStrings"
  list.each(
    [
      "Kicked",
      "VoteKicked",
      "Left",
      "Disband",
      "RemovedByServer",
      "RemovedByServerForPvPFlag",
    ],
    fn(name) {
      assert string.contains(table, name)
        as { name <> ": the group frame has text for it in a Group_Left" }
    },
  )
  assert string.contains(table, "Disconnected is not")
    as "the group frame has no text for Disconnected, so a Group_Left never carries it"
}

pub fn the_group_of_a_unit_round_trips_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_vector(
    name: "vector.opcode.0x936.body",
    body: <<
      0x01, 0x10, 0x00, 0x00, 0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    >>,
    value: UnitGroupChanged(unit_id: 4097, group_id: 5),
    encode: unit_group_changed.encode,
    decode: unit_group_changed.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x936.body_no_group",
    body: <<
      0x01, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    >>,
    value: UnitGroupChanged(unit_id: 4097, group_id: 0),
    encode: unit_group_changed.encode,
    decode: unit_group_changed.decode,
  )
}

/// The bits of a half float that holds `value` exactly, as the vector's records give them.
fn half(value: Int) -> Int {
  let assert <<bits:size(16)>> = <<int.to_float(value):float-size(16)>>
    as "a small integer is a half float"
  bits
}

fn position(x: Float, y: Float, z: Float) -> group_position.GroupPosition {
  GroupPosition(
    x: float32.to_bits(x),
    y: float32.to_bits(y),
    z: float32.to_bits(z),
  )
}

fn two_places() -> GroupMemberPositions {
  GroupMemberPositions(
    group_id: 0xABCDEF,
    world_id: 870,
    members: [
      GroupIdentity(realm_id: 7, character_id: 153),
      GroupIdentity(realm_id: 7, character_id: 154),
    ],
    positions: [position(1.5, -2.25, 3.0), position(100.0, 200.0, -300.5)],
    world_zone_ids: [1417, 35],
    flags: [2, 0],
  )
}

pub fn the_member_values_and_places_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  message_support.assert_vector(
    name: "vector.opcode.0x466.body",
    body: message_support.hex(
      "efcdab000000000007402600000000000000a351002001800c20a00c40c00c60e00c80000da0007a0c960c960bc80b00084008480a700afa0b7a0ce0080069000000a000000040",
    ),
    value: GroupMemberStats(
      group_id: 0xABCDEF,
      realm_id: 7,
      character_id: 153,
      level: 12,
      effective_level: 13,
      group_finder_mask: 5,
      unnamed_value: 9,
      stat_1: GroupStat(value_16: 100, value_8: 1),
      stat_2: GroupStat(value_16: 101, value_8: 2),
      stat_3: GroupStat(value_16: 102, value_8: 3),
      stat_4: GroupStat(value_16: 103, value_8: 4),
      stat_5: GroupStat(value_16: 104, value_8: 5),
      health: half(1000),
      max_health: half(1200),
      shield: half(300),
      max_shield: half(400),
      interrupt_armor: half(2),
      max_interrupt_armor: half(3),
      absorption: half(50),
      max_absorption: half(60),
      mana: half(500),
      max_mana: half(1000),
      healing_absorb: half(7),
      max_healing_absorb: half(8),
      phases_in: 3,
      phases_seen: 5,
      path: 2,
    ),
    encode: group_member_stats.encode,
    decode: group_member_stats.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x469.body",
    body: message_support.hex(
      "efcdab0000000000660301000080032013000000000000e000d004000000000000000000fe0100800006000002020040160200401a0200b21c4e2c000018010000100000000000000000",
    ),
    value: two_places(),
    encode: group_member_positions.encode,
    decode: group_member_positions.decode,
  )
  // The half floats of the vector read back as their numbers.
  assert half_float.client_value(half(1200)) == Ok(1200.0)
}

pub fn a_place_message_names_zones_before_flags_test() -> Nil {
  use <- owned_test.run(10_000)
  // One member in zone 1417 and in PvE combat (bit 1): the zone is the first of the two
  // 32-bit lists and the flags word the second (`0x140426bc0` reads argument 5 as flags).
  let body =
    message_support.packed([
      #(64, 3),
      #(15, 870),
      #(32, 1),
      #(14, 7),
      #(64, 153),
      #(32, float32.to_bits(1.0)),
      #(32, float32.to_bits(2.0)),
      #(32, float32.to_bits(3.0)),
      #(32, 1417),
      #(32, 2),
    ])
  message_support.assert_codec(
    name: "0x469 one member",
    body:,
    value: GroupMemberPositions(
      group_id: 3,
      world_id: 870,
      members: [GroupIdentity(realm_id: 7, character_id: 153)],
      positions: [position(1.0, 2.0, 3.0)],
      world_zone_ids: [1417],
      flags: [2],
    ),
    encode: group_member_positions.encode,
    decode: group_member_positions.decode,
  )
}
