//// The guild messages the first guild steps use, against the client's own readers and writers,
//// and the fact records that name them. Expected values come from these places.
//// - `vector.opcode.0x493.body` and the other `vector.opcode.*` records below: the emulator ran
////   the client's reader (0x140091dc0 for 0x493, 0x140091c10 for 0x497, and the rest named in
////   each `opcode.*` record) on these bytes, and each was read whole. Each body is the widths of
////   the client's reader in its order, built outside the codec under test (the fact file's
////   statement of the vector holds the same bytes, which `message_support.assert_vector` checks).
//// - `opcode.0x481` (writer 0x140091630), `opcode.0x490` (writer 0x14007e610) and `opcode.0x4b1`
////   (writers 0x1400915f0 and 0x140090b40): the client only writes these, so no reader ran on
////   them and their bodies here are the widths of the writers in their order
////   (`message_support.packed`), owing nothing to the codec under test.
//// - `lua.GuildLib.GuildResult`: the 128 result numbers, of which the table of
////   `guild_codec_result_values_test` holds each one the first guild steps send.
//// - `permission.bits`: bit n of a rank's permissions is GuildPermission row n, bit 0 means the
////   rank is not valid; the master rank's mask is checked against the loaded table only in the
////   nightly whole-data sweep, and a pull request run checks the constant.
//// - `0x1403e0b60.rule_2` and `0x1403e0b60.rule_4`: the client's own text rules for a guild name
////   (3 to 25 units) and a rank name (1 to 16 units). The reader of a wide text does not check
////   them: the client's dialog does, so a body over them is readable and decodes.
//// A float travels as its 32 bits, so a value such as 0x3f800000 is 1.0.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_message
import genesis_prime/data/message/guild_bank_state.{
  type GuildBankState, GuildBankState,
}
import genesis_prime/data/message/guild_data.{type GuildData, GuildData}
import genesis_prime/data/message/guild_info_message.{GuildInfoMessage}
import genesis_prime/data/message/guild_invite.{GuildInvite}
import genesis_prime/data/message/guild_invite_response.{GuildInviteResponse}
import genesis_prime/data/message/guild_joined.{GuildJoined}
import genesis_prime/data/message/guild_list.{GuildList}
import genesis_prime/data/message/guild_member.{type GuildMember, GuildMember}
import genesis_prime/data/message/guild_member_change.{GuildMemberChange}
import genesis_prime/data/message/guild_member_removed.{GuildMemberRemoved}
import genesis_prime/data/message/guild_message_of_the_day.{GuildMessageOfTheDay}
import genesis_prime/data/message/guild_nameplate_change.{GuildNameplateChange}
import genesis_prime/data/message/guild_operation.{
  AddRank, Demote, Disband, Invite, Kick, Leave, MakeLeader, ModifyRank,
  NominateOrVote, Other, Promote, RemoveRank, RenameRank, RequestRoster,
  SetFlags, SetInfo, SetMessageOfTheDay, SetNameplate, SetNote, SetRecruitment,
}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_perk.{GuildPerk}
import genesis_prime/data/message/guild_rank.{type GuildRank, GuildRank}
import genesis_prime/data/message/guild_ranks.{GuildRanks}
import genesis_prime/data/message/guild_register.{GuildRegister}
import genesis_prime/data/message/guild_removed.{GuildRemoved}
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_result_notice.{GuildResultNotice}
import genesis_prime/data/message/guild_result_notice_second.{
  GuildResultNoticeSecond,
}
import genesis_prime/data/message/guild_roster.{GuildRoster}
import genesis_prime/data/message/guild_standard.{
  type GuildStandard, GuildStandard,
}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/message/guild_unit_ids.{GuildUnitIds}
import genesis_prime/data/message/guild_unit_name.{GuildUnitName}
import genesis_prime/data/table/guild_permission
import genesis_prime/platform/socket/frame
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile
import support/client_tables
import support/fact_file
import support/message_support
import support/whole_data
import tools/coverage/fact_record
import tools/message_schema
import tools/owned_test
import unitest

const all = 0x7fffffffffffffff

const guild_id = 0x1122334455667788

// ---- values and the widths of the client's code, built apart from the codec

fn text(words: String) -> List(#(Int, Int)) {
  message_support.wide_text_bits(units: message_support.basic_units(words))
}

fn units(count: Int) -> List(#(Int, Int)) {
  message_support.wide_text_bits(units: list.repeat(0x61, count))
}

fn standard() -> GuildStandard {
  GuildStandard(
    background_icon: GuildStandardPart(
      part_id: 101,
      color_1: 1,
      color_2: 2,
      color_3: 3,
    ),
    foreground_icon: GuildStandardPart(
      part_id: 102,
      color_1: 4,
      color_2: 5,
      color_3: 6,
    ),
    scan_lines: GuildStandardPart(
      part_id: 103,
      color_1: 7,
      color_2: 8,
      color_3: 9,
    ),
  )
}

/// The standard in the client's order: each part's id and three colours, 14 bits each.
fn standard_bits() -> List(#(Int, Int)) {
  list.map([101, 1, 2, 3, 102, 4, 5, 6, 103, 7, 8, 9], fn(value) {
    #(14, value)
  })
}

fn rank(
  name name: String,
  permissions permissions: Int,
  tabs tabs: Int,
  withdraw withdraw: Int,
  repair repair: Int,
) -> GuildRank {
  GuildRank(
    name:,
    permissions:,
    bank_tab_flags: tabs,
    bank_withdraw_limit: withdraw,
    bank_repair_limit: repair,
  )
}

/// A slot of the ten the guild has no rank in: no name and the permissions 0x1.
fn padding() -> GuildRank {
  rank(name: "", permissions: 1, tabs: 0, withdraw: 0, repair: 0)
}

fn full_ranks(master master: Int) -> List(GuildRank) {
  [
    rank(
      name: "Master",
      permissions: master,
      tabs: 0x38,
      withdraw: all,
      repair: all,
    ),
    rank(name: "Council", permissions: 4, tabs: 0, withdraw: 0, repair: 0),
    rank(name: "Member", permissions: 4, tabs: 0, withdraw: 0, repair: 0),
    ..list.repeat(padding(), 7)
  ]
}

fn member(character_id character_id: Int, name name: String) -> GuildMember {
  GuildMember(
    realm_id: 1,
    character_id:,
    rank_index: 2,
    name:,
    gender: 1,
    class_id: 3,
    path: 2,
    level: 20,
    last_online_days: 0x3f800000,
    pvp_wins: 5,
    pvp_losses: 6,
    pvp_draws: 7,
    note: "Hi",
    field_14: 8,
    plot_index: 9,
  )
}

fn bank(withdrawn withdrawn: Int, repair repair: Int) -> GuildBankState {
  GuildBankState(
    money_withdrawn_today: withdrawn,
    items_withdrawn_today: counting(from: 1, count: 40),
    money_repair_today: repair,
  )
}

/// The bytes `from`, `from + 1` and on, `count` of them.
fn counting(from from: Int, count count: Int) -> BitArray {
  int.range(from:, to: from + count, with: <<>>, run: fn(bytes, byte) {
    <<bytes:bits, byte>>
  })
}

/// A guild of the vectors: `full` is the one with three ranks, a bank tab and a perk; the other
/// has ten padding slots and nothing else.
fn guild(id id: Int, name name: String, full full: Bool) -> GuildData {
  let ranks = case full {
    True -> full_ranks(master: 0x28003ffc)
    False -> list.repeat(padding(), 10)
  }
  let assert [r1, r2, r3, r4, r5, r6, r7, r8, r9, r10] = ranks
    as "a guild holds ten rank slots"
  GuildData(
    guild_id: id,
    name:,
    flags: 1,
    guild_type: 2,
    rank_1: r1,
    rank_2: r2,
    rank_3: r3,
    rank_4: r4,
    rank_5: r5,
    rank_6: r6,
    rank_7: r7,
    rank_8: r8,
    rank_9: r9,
    rank_10: r10,
    standard: standard(),
    member_count: 3,
    online_count: 2,
    influence: 500,
    bonus_influence_remaining: 40,
    money: 123_456_789,
    war_coins: 7,
    bank_tab_count: case full {
      True -> 2
      False -> 0
    },
    bank_tab_name_1: case full {
      True -> "Tab"
      False -> ""
    },
    bank_tab_name_2: "",
    bank_tab_name_3: "",
    bank_tab_name_4: "",
    bank_tab_name_5: "",
    bank_tab_name_6: "",
    bank_tab_name_7: "",
    bank_tab_name_8: "",
    bank_tab_name_9: "",
    bank_tab_name_10: "",
    field_33: counting(from: 1, count: 16),
    perks: case full {
      True -> [GuildPerk(field_1: 77, field_2: 0x3f800000)]
      False -> []
    },
    message_of_the_day: case full {
      True -> "Hi"
      False -> ""
    },
    info_message: "",
    queue_state: 5,
    pvp_wins: 0x17161514,
    pvp_losses: 0x1b1a1918,
    pvp_draws: 0x1f1e1d1c,
    pvp_rating: 0x23222120,
    field_42: counting(from: 36, count: 8),
    creation_date_days: 0x40000000,
  )
}

fn ranks_message(ranks: List(GuildRank)) -> guild_ranks.GuildRanks {
  let assert [r1, r2, r3, r4, r5, r6, r7, r8, r9, r10] = ranks
    as "a guild holds ten rank slots"
  GuildRanks(
    realm_id: 1,
    guild_id:,
    rank_1: r1,
    rank_2: r2,
    rank_3: r3,
    rank_4: r4,
    rank_5: r5,
    rank_6: r6,
    rank_7: r7,
    rank_8: r8,
    rank_9: r9,
    rank_10: r10,
  )
}

fn register_bits(
  unit_id unit_id: Int,
  guild_type guild_type: Int,
  names names: List(List(#(Int, Int))),
) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(32, unit_id), #(4, guild_type)],
      list.flatten(names),
      standard_bits(),
      [#(1, 0)],
    ]),
  )
}

fn register_value(
  name name: String,
  master master: String,
  council council: String,
  member member: String,
) -> guild_register.GuildRegister {
  GuildRegister(
    unit_id: 0x0A0B0C0D,
    guild_type: 2,
    name:,
    master_rank_name: master,
    council_rank_name: council,
    member_rank_name: member,
    standard: standard(),
    alternate_cost: 0,
  )
}

// ---- the listed tests

pub fn guild_codec_register_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // The writer 0x140091630 lays out the registrar's unit id (32 bits), the guild type (4), the
  // guild's name and the master, council and member rank names, in the order GuildLib.Create
  // passes them (wide texts), the standard (12 values of 14 bits) and one bit.
  message_support.assert_codec(
    name: "0x481",
    body: register_bits(unit_id: 0x0A0B0C0D, guild_type: 2, names: [
      text("Moon"),
      text("Boss"),
      text("Mid"),
      text("Low"),
    ]),
    value: register_value(
      name: "Moon",
      master: "Boss",
      council: "Mid",
      member: "Low",
    ),
    encode: guild_register.encode,
    decode: guild_register.decode,
  )
  // The two other guild types of the 4 bits and the unit id 0 the client sends from anywhere
  // but a registrar.
  message_support.assert_codec(
    name: "0x481 with no registrar",
    body: register_bits(unit_id: 0, guild_type: 15, names: [
      text("A"),
      text("B"),
      text("C"),
      text("D"),
    ]),
    value: guild_register.GuildRegister(
      ..register_value(name: "A", master: "B", council: "C", member: "D"),
      unit_id: 0,
      guild_type: 15,
    ),
    encode: guild_register.encode,
    decode: guild_register.decode,
  )
  // A frame of the client's whole body reaches the message's variant through the dispatcher.
  let body =
    register_bits(unit_id: 0x0A0B0C0D, guild_type: 2, names: [
      text("Moon"),
      text("Boss"),
      text("Mid"),
      text("Low"),
    ])
  assert client_message.decode(message_id: 0x0481, body:)
    == Ok(
      client_message.GuildRegister(register_value(
        name: "Moon",
        master: "Boss",
        council: "Mid",
        member: "Low",
      )),
    )
    as "0x0481 decodes to the register message"
}

pub fn guild_codec_register_text_limits_test() -> Nil {
  use <- owned_test.run(10_000)
  // Rule 2 (0x1403e0b60.rule_2) holds a guild name to 3 to 25 units and rule 4
  // (0x1403e0b60.rule_4) a rank name to 1 to 16: the dialog checks them, the reader of a wide
  // text does not, so a body over a rule is readable and decodes. The server's own check of
  // the rule is the next step's.
  let rows = [
    #("25 and 16 units, the rules' limits", 25, 16),
    #("26 and 17 units, one over each rule", 26, 17),
    #("1 and 0 units, under each rule", 1, 0),
    #("127 units, the last the 7-bit count holds", 127, 127),
    #("128 units, the first that needs the 15-bit count", 128, 128),
  ]
  list.each(rows, fn(row) {
    let #(label, name_units, rank_units) = row
    message_support.assert_codec(
      name: "0x481, " <> label,
      body: register_bits(unit_id: 7, guild_type: 1, names: [
        units(name_units),
        units(rank_units),
        units(rank_units),
        units(rank_units),
      ]),
      value: register_value(
        name: string.repeat("a", name_units),
        master: string.repeat("a", rank_units),
        council: string.repeat("a", rank_units),
        member: string.repeat("a", rank_units),
      )
        |> fn(value) {
          guild_register.GuildRegister(..value, unit_id: 7, guild_type: 1)
        },
      encode: guild_register.encode,
      decode: guild_register.decode,
    )
  })
  // The longest name the 15-bit count holds goes through the codec whole (a prefix check of a body
  // that long is quadratic, so it is made once here).
  let longest =
    register_value(
      name: string.repeat("a", 32_767),
      master: "B",
      council: "C",
      member: "D",
    )
  let assert Ok(longest_body) = guild_register.encode(longest)
    as "32767 units fit in the 15-bit count"
  assert guild_register.decode(longest_body) == Ok(longest)
    as "the longest name reads back"
  // The writer counts a text in 15 bits: a name of 32768 units cannot be written.
  assert guild_register.encode(register_value(
      name: string.repeat("a", 32_768),
      master: "B",
      council: "C",
      member: "D",
    ))
    == Error(bit_stream.TextTooLong("name", 32_768, 32_767))
    as "a name over the 15-bit count is refused when written"
  // Bytes the client's reader refuses: a count with fewer units behind it than it says, and a
  // surrogate half with no pair.
  let short =
    message_support.packed(
      list.flatten([
        [#(32, 7), #(4, 1)],
        [#(1, 0), #(7, 5), #(16, 0x61), #(16, 0x62)],
      ]),
    )
  assert guild_register.decode(short) == Error(bit_stream.EndOfData)
    as "a name that says 5 units and holds 2 is cut inside a field"
  let lone_half =
    register_bits(unit_id: 7, guild_type: 1, names: [
      message_support.wide_text_bits(units: [0xD800]),
      text("B"),
      text("C"),
      text("D"),
    ])
  assert guild_register.decode(lone_half) == Error(bit_stream.InvalidText)
    as "a surrogate half with no pair is not text"
}

fn operation_bits(
  rank rank: Int,
  data data: Int,
  name name: List(#(Int, Int)),
  operation operation: Int,
) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(14, 1), #(64, guild_id), #(32, rank), #(64, data)],
      name,
      [#(6, operation)],
    ]),
  )
}

fn operation_value(
  rank rank: Int,
  data data: Int,
  name name: String,
  operation operation: guild_operation.GuildOperation,
) -> guild_operation_request.GuildOperationRequest {
  GuildOperationRequest(realm_id: 1, guild_id:, rank:, data:, name:, operation:)
}

pub fn guild_codec_operation_vectors_test() -> Nil {
  use <- owned_test.run(10_000)
  // The writers 0x1400915f0 and 0x140090b40 lay out the guild's identity (14 + 64 bits), a
  // rank in 32 bits, a data value in 64 bits, a text and the operation in 6 bits. The numbers
  // and what each operation fills are the senders' (`opcode.0x4b1`).
  let rows = [
    #("disband", 1, 0, 0, "", Disband),
    #("add rank", 2, 2, 0, "Scout", AddRank),
    #("remove rank", 3, 2, 0, "", RemoveRank),
    #("modify rank", 4, 2, 0x800, "", ModifyRank),
    #("nominate or vote", 5, 0, 1, "", NominateOrVote),
    #("promote", 6, 0, 0, "Bo", Promote),
    #("demote", 7, 0, 0, "Bo", Demote),
    #("invite", 8, 0, 0, "Jo", Invite),
    #("kick", 9, 0, 0, "Bo", Kick),
    #("leave", 10, 0, 0, "", Leave),
    #("request roster", 11, 0, 0, "", RequestRoster),
    #("rename rank", 15, 1, 0, "Elder", RenameRank),
    #("set nameplate", 16, 0, 0, "", SetNameplate),
    #("make leader", 21, 0, 1, "Bo", MakeLeader),
    #("set message of the day", 27, 0, 0, "Hi", SetMessageOfTheDay),
    #("set note", 28, 0, 0, "Tank", SetNote),
    #("set flags", 29, 0, 1, "", SetFlags),
    #("set info", 33, 0, 0, "We raid", SetInfo),
    #("set recruitment", 39, 0, 1, "", SetRecruitment),
    #("modify rank, marked valid", 4, 9, 0x28003ffd, "", ModifyRank),
    #("rename the lowest rank", 15, 9, 0, "Recruit", RenameRank),
    #("an operation the schema does not name", 12, 0, 0, "", Other(12)),
  ]
  list.each(rows, fn(row) {
    let #(label, number, rank, data, name, operation) = row
    assert guild_operation.to_value(operation) == number
      as { label <> ": the operation's number" }
    let body = operation_bits(rank:, data:, name: text(name), operation: number)
    let value = operation_value(rank:, data:, name:, operation:)
    message_support.assert_codec(
      name: "0x4B1 " <> label,
      body:,
      value:,
      encode: guild_operation_request.encode,
      decode: guild_operation_request.decode,
    )
    assert client_message.decode(message_id: 0x04B1, body:)
      == Ok(client_message.GuildOperationRequest(value))
      as { label <> ": 0x04B1 decodes to the operation message" }
  })
}

pub fn guild_codec_invite_and_response_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x491: the emulator ran the reader 0x1400922d0 on these bytes.
  message_support.assert_vector(
    name: "vector.opcode.0x491.body",
    body: message_support.hex(
      "084d006f006f006e00044a006f0001000000220400000000000000",
    ),
    value: GuildInvite(
      guild_name: "Moon",
      inviter_name: "Jo",
      flags: 1,
      guild_type: 2,
      field_5: 0x42,
    ),
    encode: guild_invite.encode,
    decode: guild_invite.decode,
  )
  // 0x490: the writer 0x14007e610 writes one bit, 1 to accept and 0 to decline.
  list.each([1, 0], fn(answer) {
    message_support.assert_codec(
      name: "0x490 answer " <> int.to_string(answer),
      body: message_support.packed([#(1, answer)]),
      value: GuildInviteResponse(accepted: answer),
      encode: guild_invite_response.encode,
      decode: guild_invite_response.decode,
    )
    assert client_message.decode(
        message_id: 0x0490,
        body: message_support.packed([#(1, answer)]),
      )
      == Ok(
        client_message.GuildInviteResponse(GuildInviteResponse(accepted: answer)),
      )
      as "0x0490 decodes to the response message"
  })
}

pub fn guild_codec_guild_data_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x493: the guild (ten rank slots), the player's member record, the bank state and the
  // nameplate bit.
  message_support.assert_vector(
    name: "vector.opcode.0x493.body",
    body: message_support.hex(
      "8877665544332211084d006f006f006e0001000000c2d00410063007400750062007c0ff03808203000000000000f0fffffffffffffff7ffffffffffffffe73004f0065007e00630069006c00640000000000000000000000000000000000000000000000000000000c0d0045006d0062006500620074000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000010000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000010000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000005006040002c0006006100005800170061c000840023000000020000000401f00008002000050d1bc7500000000700000002000000060400510062006000000000000000000102030405060708090a0b0c0d0e0f00011000000d004000000fe102001a4010094a2c2e20223436383a3c3e30324446484a4c4e4042545650500000028001002000000000000100000002050027803680000004000000080020000000000f0a7000000c0000000e0000000800009200d0001000020010000007d00000000000020406080a0c0e00021416181a1c1e10122426282a2c2e20223436383a3c3e30324446484a4c4e40405fa00000000000020",
    ),
    value: GuildJoined(
      guild: guild(id: guild_id, name: "Moon", full: True),
      member: member(character_id: 0x42, name: "Jo"),
      bank_state: bank(withdrawn: 1000, repair: 2000),
      nameplate_flag: 1,
    ),
    encode: guild_joined.encode,
    decode: guild_joined.decode,
  )
  // 0x497: the count of guilds and the index of the guild whose nameplate flag is set, then the guilds, then one member record and
  // one bank state for each guild, column by column.
  message_support.assert_vector(
    name: "vector.opcode.0x497.body",
    body: message_support.hex(
      "0200000009000000110000000000000006530075006e000100000002100000000000000000000000000000000000000000000000000000000010000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000010000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000010000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000005006040002c0006006100005800170061c000840023000000020000000401f00008002000050d1bc7500000000700000000000000000000000000000000000102030405060708090a0b0c0d0e0f000010000000000508a0a8b0b8c0c8d0d8e0e8f0f90109111921293139414951500000020110000000000000083298032803080000000000108000000000000000000000000000000000000000000000000000000000800000000000000000000000000000000000000000000000000000000080000000000000000000000000000000000000000000000000000000008000000000000000000000000000000000000000000000000000000000800000000000000000000000000000000000000000000000000000000080000000000000000000000000000000000000000000000000000000008000000000000000000000000000000000000000000000000000000000800000000000000000000000000000000000000000000000000000000080000000000000000000000000000000000000000000000000000000008000000000000000000000000000000000000000000000000000000280302000160003003088002c00038030e000420011800000010000000a00f000040010000a868de3a0000000038000000000000000000000000000000000008101820283038404850586068707880000000000000284585c5054686c6064787c7074888c8084989c9094a8aca0a000000500020040000000000002000000040a004f006d00000008000000000050000000000e04f01000080010000c0010000000112401a00020000400200004000300400000000000020000000402004f006d00000008000000000050000000000e04f01000080010000c0010000000112401a000200004002000040000000000000004080c0004181c1014282c2024383c3034484c4044585c5054686c6064787c7074888c8084989c9098a00000000000000c0000000000000004080c0004181c1014282c2024383c3034484c4044585c5054686c6064787c7074888c8084989c9090a0100000000000000",
    ),
    value: GuildList(
      nameplate_guild_index: 9,
      guilds: [
        guild(id: 0x11, name: "Sun", full: False),
        guild(id: 0x22, name: "Sea", full: False),
      ],
      members: [
        member(character_id: 0x42, name: "Jo"),
        member(character_id: 0x43, name: "Bo"),
      ],
      bank_states: [
        bank(withdrawn: 1, repair: 2),
        bank(withdrawn: 3, repair: 4),
      ],
    ),
    encode: guild_list.encode,
    decode: guild_list.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x497.empty_body",
    body: message_support.hex("0000000009000000"),
    value: GuildList(
      nameplate_guild_index: 9,
      guilds: [],
      members: [],
      bank_states: [],
    ),
    encode: guild_list.encode,
    decode: guild_list.decode,
  )
  // A guild list whose members are fewer than its guilds cannot be written: the three columns
  // share one count.
  assert result.is_error(
    guild_list.encode(
      GuildList(
        nameplate_guild_index: 9,
        guilds: [guild(id: 0x11, name: "Sun", full: False)],
        members: [],
        bank_states: [bank(withdrawn: 1, repair: 2)],
      ),
    ),
  )
    as "a list whose members are fewer than its guilds is refused when written"
  // Each field the reader settles names its fact key, and each the reader cannot settle is
  // marked open with its question; these are the open ones.
  let assert Ok(text) =
    simplifile.read("src/genesis_prime/data/message/schema.toml")
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let from_messages =
    list.filter(schema.messages, fn(message) {
      string.starts_with(message.name, "guild_")
    })
    |> list.flat_map(fn(message) {
      list.map(message.fields, fn(field) { #(message.name, field) })
    })
  let from_records =
    list.filter(schema.records, fn(record) {
      string.starts_with(record.name, "guild_")
    })
    |> list.flat_map(fn(record) {
      list.map(record.fields, fn(field) { #(record.name, field) })
    })
  let fields = list.append(from_messages, from_records)
  assert list.length(fields) > 100
    as "the guild messages and records hold their fields"
  list.each(fields, fn(pair) {
    let #(owner, field) = pair
    let name = owner <> "." <> field.name
    case field.open {
      Some(question) -> {
        assert field.named_by == None
          as { name <> " is open: it names no fact as its name" }
        assert string.contains(question, "?")
          && string.ends_with(question, ").")
          as { name <> " is open: a question that ends with its fact key" }
      }
      None -> {
        assert field.named_by != None || field.safe_by != None
          as { name <> " is settled: it names the fact that names it" }
      }
    }
  })
  let open =
    list.filter_map(fields, fn(pair) {
      let #(owner, field) = pair
      case field.open {
        Some(_) -> Ok(owner <> "." <> field.name)
        None -> Error(Nil)
      }
    })
    |> list.sort(string.compare)
  assert open
    == [
      "guild_data.field_33",
      "guild_data.field_42",
      "guild_invite.field_5",
      "guild_member.field_14",
      "guild_perk.field_1",
      "guild_perk.field_2",
    ]
    as "the open fields are the ones the reader does not settle, and no other"
}

/// The master's mask, one bit for each GuildPermission row the client's guild type 1 uses (bit 1
/// of guild_type_enum_flags). The table is read in the whole-data sweep, not in a pull request.
const master_mask = 0x28003ffc

pub fn guild_codec_master_mask_matches_table_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let mask =
    list.filter(guild_permission.all(client_tables.every_table()), fn(row) {
      int.bitwise_and(row.guild_type_enum_flags, 2) != 0
    })
    |> list.fold(0, fn(mask, row) {
      int.bitwise_or(mask, int.bitwise_shift_left(1, row.id))
    })
  assert mask == master_mask
    as "the table's rows for the guild type give the master's mask"
}

pub fn guild_codec_padding_rank_reads_invalid_test() -> Nil {
  use <- owned_test.run(60_000)
  let mask = master_mask
  assert int.bitwise_and(mask, 1) == 0
    as "the master's mask has bit 0 clear: no row 0 to make"
  // 0x4C5 holds ten slots; the slots after the three ranks are padding with the permissions
  // 0x1 and no name, which the client's own reader keeps as ranks whose bit 0 is set.
  let ranks = full_ranks(master: mask)
  let value = ranks_message(ranks)
  message_support.assert_vector(
    name: "vector.opcode.0x4c5.body",
    body: message_support.hex(
      "0100e29d5915d18c480443134018c01c001d4019801c00ff0f000a0e000000000000c0ffffffffffffffdfffffffffffffff9fc310c01b401d801bc018401a001b000100000000000000000000000000000000000000000000000000000043134019401b80184019801c00010000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000",
    ),
    value:,
    encode: guild_ranks.encode,
    decode: guild_ranks.decode,
  )
  let assert Ok(decoded) =
    guild_ranks.decode(message_support.hex(
      "0100e29d5915d18c480443134018c01c001d4019801c00ff0f000a0e000000000000c0ffffffffffffffdfffffffffffffff9fc310c01b401d801bc018401a001b000100000000000000000000000000000000000000000000000000000043134019401b80184019801c00010000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000",
    ))
  let slots = [
    decoded.rank_1,
    decoded.rank_2,
    decoded.rank_3,
    decoded.rank_4,
    decoded.rank_5,
    decoded.rank_6,
    decoded.rank_7,
    decoded.rank_8,
    decoded.rank_9,
    decoded.rank_10,
  ]
  assert list.length(slots) == 10 as "the message holds ten slots"
  assert decoded.rank_1.permissions == mask
    && int.bitwise_and(decoded.rank_1.permissions, 1) == 0
    as "the master reads as valid: its bit 0 is clear"
  list.each(list.drop(slots, 3), fn(slot) {
    assert slot == padding()
      as "a padding slot decodes with no name and the permissions 0x1"
    assert slot.name == "" && int.bitwise_and(slot.permissions, 1) == 1
      as "a padding slot reads as a rank whose bit 0 is set, so the client counts it invalid"
  })
}

pub fn guild_codec_roster_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x4A0: the guild's identity, a count and that many member records, then the done bit.
  message_support.assert_vector(
    name: "vector.opcode.0x4a0.body",
    body: message_support.hex(
      "0100e29d5915d18c4884000000400020040000000000002000000040a004f006d00000008000000000050000000000e04f01000080010000c0010000000112401a00020000400200004000300400000000000020000000402004f006d00000008000000000050000000000e04f01000080010000c0010000000112401a000200004002000040",
    ),
    value: GuildRoster(
      realm_id: 1,
      guild_id:,
      members: [
        member(character_id: 0x42, name: "Jo"),
        member(character_id: 0x43, name: "Bo"),
      ],
      done: 1,
    ),
    encode: guild_roster.encode,
    decode: guild_roster.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x4a0.empty_body",
    body: message_support.hex("0140010000000000000000000000"),
    value: GuildRoster(realm_id: 1, guild_id: 5, members: [], done: 0),
    encode: guild_roster.encode,
    decode: guild_roster.decode,
  )
  // 0x4A3: one member record and the two counts; 0x4A2: the removed member's identity and the
  // two counts.
  message_support.assert_vector(
    name: "vector.opcode.0x4a3.body",
    body: message_support.hex(
      "0100e29d5915d18c48440020040000000000002000000040a004f006d00000008000000000050000000000e04f01000080010000c0010000000112401a00020000400200004001c00000",
    ),
    value: GuildMemberChange(
      realm_id: 1,
      guild_id:,
      member: member(character_id: 0x42, name: "Jo"),
      member_count: 5,
      online_count: 3,
    ),
    encode: guild_member_change.encode,
    decode: guild_member_change.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x4a2.body",
    body: message_support.hex(
      "0100e29d5915d18c48440020040000000000004000200000",
    ),
    value: GuildMemberRemoved(
      realm_id: 1,
      guild_id:,
      removed_realm_id: 1,
      removed_character_id: 0x42,
      member_count: 4,
      online_count: 2,
    ),
    encode: guild_member_removed.encode,
    decode: guild_member_removed.decode,
  )
}

pub fn guild_codec_unit_guild_ids_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x4D4: the unit's id, a count in 8 bits and that many guild ids (reader 0x1400930d0).
  message_support.assert_vector(
    name: "vector.opcode.0x4d4.body",
    body: message_support.hex("040302010288776655443322110100000000000000"),
    value: GuildUnitIds(unit_id: 0x01020304, guild_ids: [guild_id, 1]),
    encode: guild_unit_ids.encode,
    decode: guild_unit_ids.decode,
  )
}

pub fn guild_codec_roster_offline_days_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // The days since a member was last online are a float below 0 for one who is not in the
  // world (0x140090590): -1.5 is the bits 0xbfc00000.
  message_support.assert_vector(
    name: "vector.opcode.0x4a0.offline_body",
    body: message_support.hex(
      "0100e29d5915d18c4844000000400020040000000000002000000040a004f006d00000008000000000050000000000f06f01000080010000c0010000000112401a000200004002000040",
    ),
    value: GuildRoster(
      realm_id: 1,
      guild_id:,
      members: [
        GuildMember(
          ..member(character_id: 0x42, name: "Jo"),
          last_online_days: 0xbfc00000,
        ),
      ],
      done: 1,
    ),
    encode: guild_roster.encode,
    decode: guild_roster.decode,
  )
}

pub fn guild_roster_of_500_fits_the_message_limit_test() -> Nil {
  use <- owned_test.run(10_000)
  // A guild holds at most 500 members (a guess the server makes) and a note 32 units; 30 units
  // is over any character name.
  let longest =
    GuildMember(
      ..member(character_id: all, name: string.repeat("a", 30)),
      note: string.repeat("a", 32),
    )
  let roster =
    GuildRoster(
      realm_id: 1,
      guild_id:,
      members: list.repeat(longest, 500),
      done: 1,
    )
  let assert Ok(body) = guild_roster.encode(roster) as "0x4A0 encodes"
  // A frame is its size in 4 bytes, the message id in 2 and the body.
  assert bit_array.byte_size(body) + 6 <= frame.size_limit
}

/// Every result number the first guild steps send, with the name the client's GuildLib gives it.
fn sent_results() -> List(#(Int, guild_result.GuildResult)) {
  [
    #(0, guild_result.Success),
    #(1, guild_result.AtMaxGuildCount),
    #(3, guild_result.InvalidGuildName),
    #(4, guild_result.NotInAGuild),
    #(5, guild_result.RankLacksSufficientPermissions),
    #(6, guild_result.UnknownCharacter),
    #(7, guild_result.CharacterCannotJoinMoreGuilds),
    #(8, guild_result.CharacterAlreadyHasAGuildInvite),
    #(10, guild_result.GuildmasterCannotLeaveGuild),
    #(11, guild_result.CharacterNotInYourGuild),
    #(12, guild_result.CannotKickHigherOrEqualRankedMember),
    #(13, guild_result.KickedMember),
    #(14, guild_result.NoPendingInvites),
    #(15, guild_result.PendingInviteExpired),
    #(23, guild_result.InvalidRankName),
    #(32, guild_result.InviteAccepted),
    #(33, guild_result.InviteDeclined),
    #(34, guild_result.GuildNameUnavailable),
    #(35, guild_result.GuildDisbanded),
    #(40, guild_result.MemberQuit),
    #(44, guild_result.KickedYou),
    #(46, guild_result.YouQuit),
    #(47, guild_result.YouJoined),
    #(51, guild_result.CannotInviteGuildFull),
    #(61, guild_result.YouCreated),
    #(63, guild_result.VendorOutOfRange),
    #(76, guild_result.AlreadyAMember),
    #(99, guild_result.NotHighEnoughLevel),
    #(113, guild_result.NotEnoughCredits),
    #(117, guild_result.InviteSent),
    #(119, guild_result.Busy),
    #(127, guild_result.InviteRestrictedNoEntitlement),
  ]
}

pub fn guild_codec_result_values_test() -> Nil {
  use <- owned_test.run(10_000)
  // `lua.GuildLib.GuildResult` gives each number; the result is the last 8 bits of 0x4C9 and
  // 0x4CA (reader 0x140091e50, shared), after the identity, the rank index and a name.
  assert list.length(sent_results()) == 32 as "the steps send 32 results"
  list.each(sent_results(), fn(row) {
    let #(number, result) = row
    let label = "result " <> int.to_string(number)
    assert guild_result.to_value(result) == number
      && guild_result.from_value(number) == result
      as { label <> ": the number and the named result are each other's" }
    let body =
      message_support.packed(
        list.flatten([
          [#(14, 1), #(64, guild_id), #(32, 2)],
          text("Jo"),
          [#(8, number)],
        ]),
      )
    message_support.assert_codec(
      name: "0x4C9 " <> label,
      body:,
      value: GuildResultNotice(
        realm_id: 1,
        guild_id:,
        rank_index: 2,
        name: "Jo",
        result:,
      ),
      encode: guild_result_notice.encode,
      decode: guild_result_notice.decode,
    )
    message_support.assert_codec(
      name: "0x4CA " <> label,
      body:,
      value: GuildResultNoticeSecond(
        realm_id: 1,
        guild_id:,
        rank_index: 2,
        name: "Jo",
        result:,
      ),
      encode: guild_result_notice_second.encode,
      decode: guild_result_notice_second.decode,
    )
  })
  // A number the table does not name, 114, and one past it, 200, keep their number.
  list.each([114, 200], fn(number) {
    assert guild_result.from_value(number) == guild_result.Other(number)
      && guild_result.to_value(guild_result.Other(number)) == number
      as { "result " <> int.to_string(number) <> " is kept as its number" }
  })
  // The vectors the emulator ran the readers on.
  let value = fn(result) {
    GuildResultNotice(
      realm_id: 1,
      guild_id:,
      rank_index: 2,
      name: "Jo",
      result:,
    )
  }
  message_support.assert_vector(
    name: "vector.opcode.0x4c9.body",
    body: message_support.hex("0100e29d5915d18c4884000000008112c01b400f"),
    value: value(guild_result.YouCreated),
    encode: guild_result_notice.encode,
    decode: guild_result_notice.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x4ca.body",
    body: message_support.hex("0100e29d5915d18c4884000000008112c01b400f"),
    value: GuildResultNoticeSecond(
      realm_id: 1,
      guild_id:,
      rank_index: 2,
      name: "Jo",
      result: guild_result.YouCreated,
    ),
    encode: guild_result_notice_second.encode,
    decode: guild_result_notice_second.decode,
  )
}

pub fn guild_codec_nameplate_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x4AE: the unit's id, the guild's name and the guild type (reader 0x140093050).
  message_support.assert_vector(
    name: "vector.opcode.0x4ae.body",
    body: message_support.hex("04030201084d006f006f006e0002"),
    value: GuildUnitName(unit_id: 0x01020304, guild_name: "Moon", guild_type: 2),
    encode: guild_unit_name.encode,
    decode: guild_unit_name.decode,
  )
  // 0x4AC: the guild's identity alone; 0x495, which removes the guild, has the same layout.
  message_support.assert_vector(
    name: "vector.opcode.0x4ac.body",
    body: message_support.hex("0100e29d5915d18c4804"),
    value: GuildNameplateChange(realm_id: 1, guild_id:),
    encode: guild_nameplate_change.encode,
    decode: guild_nameplate_change.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x495.body",
    body: message_support.hex("0100e29d5915d18c4804"),
    value: GuildRemoved(realm_id: 1, guild_id:),
    encode: guild_removed.encode,
    decode: guild_removed.decode,
  )
}

pub fn client_facts_guild_records_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each record exists and names the address or the table row it rests on.
  let readers = [
    #("opcode.0x481", "0x140091630"),
    #("opcode.0x490", "0x14007e610"),
    #("opcode.0x4b1", "0x1400915f0"),
    #("opcode.0x491", "0x1400922d0"),
    #("opcode.0x493", "0x140091dc0"),
    #("opcode.0x497", "0x140091c10"),
    #("opcode.0x4a0", "0x140091f70"),
    #("opcode.0x4a3", "0x140092060"),
    #("opcode.0x4a2", "0x140092160"),
    #("opcode.0x495", "0x1400852f0"),
    #("opcode.0x4ac", "0x1400852f0"),
    #("opcode.0x4ae", "0x140093050"),
    #("lua.GuildLib.GuildResult", "0x140c30dd0"),
    #("0x1403e0b60.rule_2", "0x1403e0df7"),
    #("0x1403e0b60.rule_4", "0x1403e0e17"),
    #("GameFormula.764", "GameFormula 764"),
    #("GameFormula.1044", "0x14075d4f0"),
    #("permission.bits", "GuildPermission"),
    #("0x140c49500", "0x46"),
  ]
  list.each(readers, fn(row) {
    let #(key, named) = row
    assert fact_record.has_record(facts: fact_file.records(), key:)
      as { "the fact file holds " <> key }
    let assert Ok(statement) = fact_file.statement(record: key)
      as { key <> " has a statement" }
    assert string.contains(statement, named)
      || string.contains(key, named)
      || string.contains(proof_of(key), named)
      as { key <> " names " <> named }
  })
  // The function records of the readers and writers, each keyed by its own address.
  let functions = [
    "0x140090230", "0x1400904f0", "0x140090470", "0x140090530", "0x1400901b0",
    "0x140090790", "0x140090730", "0x140090590", "0x140090840", "0x140091630",
    "0x1400915f0", "0x140090b40", "0x14007e610", "0x140584360", "0x1400922d0",
    "0x140091dc0", "0x140091c10", "0x140091f70", "0x140092060", "0x140092160",
    "0x140091e50", "0x140092230", "0x140093050",
  ]
  list.each(functions, fn(key) {
    assert fact_record.has_record(facts: fact_file.records(), key:)
      as { "the fact file holds the function " <> key }
  })
  // The vectors give their bytes (`fact_file.gives` is checked where each is used above).
  list.each(
    [
      "0x493", "0x497", "0x491", "0x4a0", "0x4a3", "0x4a2", "0x4ae", "0x4ac",
      "0x495", "0x4c9", "0x4ca", "0x4c5",
    ],
    fn(id) {
      let key = "vector.opcode." <> id <> ".body"
      assert fact_record.has_record(facts: fact_file.records(), key:)
        as { "the fact file holds " <> key }
    },
  )
}

fn proof_of(key: String) -> String {
  let assert Ok(text) =
    simplifile.read(
      ".claude/skills/decoding-the-client/references/client-facts.toml",
    )
    as "the fact file is committed"
  case string.split(text, "[\"" <> key <> "\"]") {
    [_, after, ..] ->
      case string.split(after, "\n[") {
        [record, ..] -> record
        [] -> ""
      }
    _ -> ""
  }
}

pub fn guild_codec_motd_and_info_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  // The emulator ran the client's readers on these bytes (the handlers 0x14057d9f0 of 0x4A5
  // and 0x14057dae0 of 0x48F read the identity and a wide text). The second holds a line break.
  message_support.assert_vector(
    name: "vector.opcode.0x4a5.body",
    body: message_support.hex(
      "0100e29d5915d18c488484144018401a001900084018001d0008000e00",
    ),
    value: GuildMessageOfTheDay(realm_id: 1, guild_id:, text: "Raid at 8"),
    encode: guild_message_of_the_day.encode,
    decode: guild_message_of_the_day.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x48f.body",
    body: message_support.hex(
      "0100e29d5915d18c4884891040190008c01a401a801b0019800b800280144018401a0019c01c800e00088011801c401a00",
    ),
    value: GuildInfoMessage(
      realm_id: 1,
      guild_id:,
      text: "Be kind.\nRaids: Fri",
    ),
    encode: guild_info_message.encode,
    decode: guild_info_message.decode,
  )
}
