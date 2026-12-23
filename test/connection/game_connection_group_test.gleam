//// The client's seven group requests (0x416, 0x422, 0x41A, 0x42B, 0x428, 0x446, 0x453) at the
//// connection: a body the client's own writer would not make ends the connection, and two
//// connections with the running groups service see the frames of their group. Expected values
//// come from these places.
//// - CLAUDE.md, Every change: bytes the client's own reader would refuse end the connection, with
////   the place saved first; a whole frame the server does not know is logged as unhandled and the
////   connection goes on.
//// - The writers' layouts (`opcode.0x416`, `opcode.0x422`, `opcode.0x41a`, `opcode.0x42b`,
////   `opcode.0x428`, `opcode.0x446`, `opcode.0x453`); the bodies below are their widths in order.
//// - WriteWideText 0x140336040 counts a text's units in 15 bits after a one-bit flag, and the
////   client has no shorter limit for an invite name, so the longest name is 32,767 units and a
////   body that declares more units than it holds is not one the client wrote.
//// - 0x42E is sent by GroupLib.SetLootRules (0x140743ff0, a function of the GroupLib table
////   0x140b74d50) and no row takes it yet.
//// - `Group_Join` 0x140602320 takes the roster; `ktInviteResultStrings` and
////   `ktGroupLeftResultStrings` name the result and reason values; a camp keeps the connection
////   (`opcode.0x594.character_select`, the header of `connection/world`).

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/bit_stream.{TextTooLong}
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/data/message/group_invite_result
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_member_flags_changed
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/group_result
import genesis_prime/data/message/send_chat_line
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/socket/exchange.{FromGame}
import genesis_prime/platform/step/step.{ConnectionId, LogError, WatchId}
import genesis_prime/platform/who_index
import genesis_prime/unit/exchange as unit_exchange
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/groups_desk_support as desk_support
import support/groups_service_support as service
import support/message_support
import support/who_support
import tools/coverage/sent_message
import tools/owned_test

fn text_bits(text text: String) -> List(#(Int, Int)) {
  message_support.wide_text_bits(units: message_support.basic_units(text))
}

pub fn group_codec_overlong_name_ends_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  // The whole bodies of the client's writers.
  let messages = [
    #(
      0x0416,
      message_support.packed(
        list.flatten([text_bits("Zed Qu"), text_bits("Aurin")]),
      ),
    ),
    #(
      0x0422,
      message_support.packed(
        list.flatten([text_bits("Zed Qu"), text_bits("Aurin")]),
      ),
    ),
    #(0x041A, message_support.packed([#(64, 0x1234), #(1, 1), #(32, 3)])),
    #(0x042B, message_support.packed([#(64, 0xABCDEF), #(1, 1)])),
    #(0x0428, message_support.packed([#(64, 0xABCDEF), #(14, 7), #(64, 0x99)])),
    #(0x0446, message_support.packed([#(64, 0xABCDEF), #(14, 7), #(64, 0x99)])),
    #(
      0x0453,
      message_support.packed(
        list.flatten([
          [#(64, 0x77), #(1, 1)],
          text_bits("Bo"),
          [#(1, 1)],
        ]),
      ),
    ),
  ]
  list.each(messages, fn(row) {
    let #(message_id, whole) = row
    let name = "0x" <> int.to_base16(message_id)
    assert list.contains(game_connection.taken_message_ids(), message_id)
      as { name <> " has a row: the connection takes the frame" }
    let assert Ok(cut) =
      bit_array.slice(whole, 0, bit_array.byte_size(whole) - 1)
      as "the whole body is more than a byte"
    let short = [
      #("an empty body", <<>>),
      #("one byte", <<1>>),
      #("the body without its last byte", cut),
    ]
    list.each(short, fn(row) {
      let #(what, body) = row
      expect_refused(message_id:, name:, what:, body:)
    })
    // The control: the same frame whole is taken. The character acts on it, so what it writes
    // or tells the groups service is the group feature's tests' subject, not this one's.
    let #(_, taken) =
      support.read(
        state: support.in_world(),
        bytes: support.keyed_world_message(message_id:, body: whole),
      )
    assert !rule_support.stops(taken)
      as {
        name <> " whole: the refusal above is the length, the frame is taken"
      }
  })
  // A name that declares more units than the body holds: the count of 32,767 units is the most a
  // name can declare, and three units follow it.
  let declares_too_many =
    message_support.packed([
      #(1, 1),
      #(15, 32_767),
      #(16, 0x61),
      #(16, 0x62),
      #(16, 0x63),
    ])
  expect_refused(
    message_id: 0x0416,
    name: "0x416",
    what: "a name that declares 32,767 units and holds three",
    body: declares_too_many,
  )
  // The longest name the client can write is 32,767 units; one more has no count.
  let longest = string.repeat("a", times: 32_767)
  assert bit_stream.must(
      GroupInvite(name: longest, realm_name: ""),
      group_invite.encode,
    )
    == message_support.packed(list.flatten([text_bits(longest), text_bits("")]))
    as "a name of 32,767 units is written with its 15-bit count"
  assert group_invite.encode(GroupInvite(
      name: string.repeat("a", times: 32_768),
      realm_name: "",
    ))
    == Error(TextTooLong(field: "name", units: 32_768, limit: 32_767))
    as "a name of 32,768 units has no count in the client's 15 bits"
  // A whole frame the server does not know: logged as unhandled, and the connection goes on.
  let unknown = 0x042E
  assert list.contains(sent_message.all(), unknown)
    && !list.contains(game_connection.taken_message_ids(), unknown)
    as "0x042E is a message the client sends and the server takes no row of"
  let #(state, ignored) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_message(message_id: unknown, body: <<>>),
    )
  assert rule_support.unhandled_ids(ignored) == [Some(#("unhandled", unknown))]
    as "the frame is logged as unhandled"
  assert rule_support.asked(ignored) == None
    && rule_support.writes(ignored) == []
    && !rule_support.stops(ignored)
    as "nothing is asked or written, and the connection goes on"
  let #(_, pinged) = support.read(state:, bytes: rule_support.ping(0))
  assert rule_support.writes(pinged) == [rule_support.pong(0)]
    as "the connection still answers a ping"
}

/// A body the client's own writer would not make ends the connection, the player's place saved
/// first, with one error line and nothing written.
fn expect_refused(
  message_id message_id: Int,
  name name: String,
  what what: String,
  body body: BitArray,
) -> Nil {
  let #(state, taken) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_world_message(message_id:, body:),
    )
  assert support.ask_request(taken)
    == support.save_asked(sequence: 1, place: support.entry_place())
    as {
      name
      <> " with "
      <> what
      <> ": a body the client's writer would not make ends the connection, the player's place saved first"
    }
  assert rule_support.writes(taken) == [] && !rule_support.stops(taken)
  assert list.length(rule_support.logs_of(step: taken, level: LogError)) == 1
    as "and one error line says what the client did"
  let #(_, ended) =
    support.answer(state:, taken:, outcome: support.place_saved())
  assert rule_support.effects_of(ended) == [step.Stop]
    as { name <> ": nothing is written to a client that is no client" }
}

fn joined(
  desk desk: desk_support.Desk,
  number number: Int,
) -> group_join.GroupJoin {
  let assert [join] =
    desk_support.frames(
      desk:,
      number:,
      id: group_join.message_id,
      decode: group_join.decode,
    )
    as "the player was told it joined once"
  join
}

fn results(
  desk desk: desk_support.Desk,
  number number: Int,
) -> List(#(String, group_result.GroupResult)) {
  desk_support.frames(
    desk:,
    number:,
    id: group_invite_result.message_id,
    decode: group_invite_result.decode,
  )
  |> list.map(fn(result) { #(result.name, result.result) })
}

fn left_for(
  desk desk: desk_support.Desk,
  number number: Int,
) -> List(#(Int, group_remove_reason.GroupRemoveReason)) {
  desk_support.frames(
    desk:,
    number:,
    id: group_left.message_id,
    decode: group_left.decode,
  )
  |> list.map(fn(left) { #(left.group_id, left.reason) })
}

fn flags_of(desk desk: desk_support.Desk, number number: Int) -> List(Int) {
  desk_support.frames(
    desk:,
    number:,
    id: group_member_flags_changed.message_id,
    decode: group_member_flags_changed.decode,
  )
  |> list.map(fn(changed) { changed.member_flags })
}

pub fn game_connection_group_invite_accept_leave_test() -> Nil {
  use <- owned_test.run(60_000)
  let desk = desk_support.grouped(service.started())
  assert desk_support.group_ids(desk:, number: 1) == [0x041D, 0x0427, 0x041D]
    as "the inviter is told the invite was sent, then joins, then that it was accepted"
  assert desk_support.group_ids(desk:, number: 2) == [0x041F, 0x0427]
    as "the invited player is shown the invite, then joins"
  assert results(desk:, number: 1)
    == [#("Cd Ef", group_result.Sent), #("Cd Ef", group_result.Accepted)]
  let assert [invited] =
    desk_support.frames(
      desk:,
      number: 2,
      id: group_invited.message_id,
      decode: group_invited.decode,
    )
  assert list.map(invited.members, fn(member) { member.name }) == ["Ab Cd"]
    as "the invite shows the inviter"
  let first = joined(desk:, number: 1).group
  let second = joined(desk:, number: 2).group
  assert first.group_id == second.group_id as "both are told of one group"
  assert list.map(first.members, fn(member) { member.details.name })
    == ["Ab Cd", "Cd Ef"]
  assert second.members == first.members as "both are shown the same roster"
  // 0x42b with the disband bit clear is `LeaveGroup`; a group of one is disbanded.
  let desk =
    desk_support.forget(desk)
    |> desk_support.send(
      number: 2,
      message_id: 0x042B,
      body: message_support.packed([#(64, first.group_id), #(1, 0)]),
    )
    |> desk_support.until(what: "both players left", done: fn(desk) {
      desk_support.group_ids(desk:, number: 1) != []
      && desk_support.group_ids(desk:, number: 2) != []
    })
  assert desk_support.group_ids(desk:, number: 1) == [0x042D]
  assert desk_support.group_ids(desk:, number: 2) == [0x042D]
  assert left_for(desk:, number: 2)
    == [#(first.group_id, group_remove_reason.Left)]
  assert left_for(desk:, number: 1)
    == [#(first.group_id, group_remove_reason.Disband)]
}

pub fn game_connection_group_camp_and_reenter_test() -> Nil {
  use <- owned_test.run(60_000)
  let desk = desk_support.grouped(service.started())
  let group_id = joined(desk:, number: 1).group.group_id
  let desk =
    desk_support.forget(desk)
    |> desk_support.camp(number: 2)
    |> desk_support.until(what: "player 2 shown offline", done: fn(desk) {
      desk_support.group_ids(desk:, number: 1) != []
    })
  assert desk_support.group_ids(desk:, number: 1) == [0x0437]
  // Bit 3 is offline; a member that does not lead holds no other bit.
  assert flags_of(desk:, number: 1) == [8]
  assert desk_support.group_ids(desk:, number: 2) == []
    as "nothing is written to the camped player"
  let desk =
    desk_support.forget(desk)
    |> desk_support.reenter(number: 2)
    |> desk_support.until(what: "player 2 back in its group", done: fn(desk) {
      desk_support.group_ids(desk:, number: 1) != []
      && desk_support.group_ids(desk:, number: 2) != []
    })
  assert desk_support.group_ids(desk:, number: 2) == [0x0427]
  let again = joined(desk:, number: 2).group
  assert again.group_id == group_id
  assert list.map(again.members, fn(member) {
      #(member.details.name, member.member_flags)
    })
    == [#("Ab Cd", 6), #("Cd Ef", 0)]
    as "the roster has both, the leader with bits 1 and 2 and neither offline"
  assert desk_support.group_ids(desk:, number: 1) == [0x0437]
  assert flags_of(desk:, number: 1) == [0]
}

pub fn game_connection_group_bad_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  let empty_name =
    message_support.packed(list.flatten([text_bits(""), text_bits("")]))
  let assert Ok(cut) =
    bit_array.slice(empty_name, 0, bit_array.byte_size(empty_name) - 1)
    as "the body is more than a byte"
  expect_refused(
    message_id: 0x0416,
    name: "0x416",
    what: "a short body",
    body: cut,
  )
  let #(_, taken) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_world_message(message_id: 0x0416, body: empty_name),
    )
  assert list.length(rule_support.logs_of(step: taken, level: step.LogWarning))
    == 1
    as "an invite with no name is logged"
  assert rule_support.effects_of(taken)
    |> list.all(fn(effect) {
      case effect {
        step.Log(..) -> True
        _ -> False
      }
    })
    as "and it is ignored: nothing is told, asked or written"
}

/// The state after the player invites a player by name, and the number of the watch opened on
/// the name.
fn invited_by_name(
  state: game_connection.State,
) -> #(game_connection.State, Int) {
  let body =
    message_support.packed(list.flatten([text_bits("Zed Qu"), text_bits("")]))
  let #(state, taken) =
    support.read(
      state:,
      bytes: support.keyed_world_message(message_id: 0x0416, body:),
    )
  let assert [#(WatchId(number), _)] = rule_support.watches(taken)
    as "a watch on the name"
  #(state, number)
}

pub fn game_connection_group_watch_numbers_go_on_after_a_camp_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, first) = invited_by_name(support.in_world())
  let #(state, _) = support.camp_steps(state)
  let #(state, _) =
    support.entered_again_from(
      in_character_select: state,
      character: support.world_character(),
    )
  let #(_, second) = invited_by_name(state)
  assert second > first as "no late reply to the first names the second"
}

pub fn game_connection_group_a_refused_rejoin_leaves_the_groups_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, first) = invited_by_name(support.dead_in_world().0)
  let #(state, taken) = support.read(state:, bytes: support.holocrypt())
  let #(state, taken) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(unit_exchange.FromMap(map_message.Left))),
    )
  let #(state, refused) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromGame(
          unit_exchange.FromMap(
            map_message.NotJoined(reason: map_message.NoLoadout(
              class_id: 1,
              faction_id: 166,
            )),
          ),
        ),
      ),
    )
  let effects = rule_support.effects_of(refused)
  assert list.contains(
    effects,
    support.groups_told(groups_rule.Absent(support.groups_identity())),
  )
    as "the service is told the character left the world"
  assert list.contains(effects, step.Unwatch(support.groups_watch))
    as "and is watched no more"
  assert who_support.index_tells(refused)
    == [who_index.Exit(character_id: 42, connection: ConnectionId(1))]
    as "and the who index is told the character left"
  let #(state, _) =
    support.entered_again_from(
      in_character_select: state,
      character: support.world_character(),
    )
  let #(_, second) = invited_by_name(state)
  assert second > first as "no late reply to the first names the second"
}

pub fn two_players_in_different_maps_read_each_others_party_lines_test() -> Nil {
  use <- owned_test.run(60_000)
  let elsewhere = MapId(world_id: 870, instance: 0)
  let desk =
    desk_support.open(service.started())
    |> desk_support.enter(number: 1)
    |> desk_support.enter_in(number: 2, map: elsewhere)
    |> desk_support.group_up
  let group_id = joined(desk:, number: 1).group.group_id
  let desk = desk_support.forget(desk)
  let leave = fn(desk) {
    desk_support.send(
      desk,
      number: 1,
      message_id: 0x042B,
      body: message_support.packed([#(64, group_id), #(1, 0)]),
    )
  }
  let say = fn(desk, number, text) {
    let assert Ok(body) =
      send_chat_line.encode(send_chat_line.SendChatLine(
        channel_type: 7,
        channel_id: 0,
        text: bit_stream.utf16_units(text),
        formats: [],
        chat_message_id: number,
      ))
      as "the line fits its fields"
    desk_support.send(
      desk:,
      number:,
      message_id: send_chat_line.message_id,
      body:,
    )
  }
  let chat = fn(desk, number) {
    desk_support.written_among(desk:, number:, ids: [0x01C2, 0x01C8, 0x01D3])
  }
  let heard = fn(desk, number) {
    desk_support.frames(
      desk:,
      number:,
      id: chat_line.message_id,
      decode: chat_line.decode,
    )
    |> list.map(fn(line) {
      #(
        line.channel_type,
        line.sender_name,
        bit_stream.from_utf16(line.text),
        line.unit_id,
      )
    })
  }
  let desk =
    say(desk, 1, "over here")
    |> desk_support.until(what: "player 2 hears the line", done: fn(desk) {
      chat(desk, 1) != [] && chat(desk, 2) != []
    })
  assert chat(desk, 1) == [0x01C2] && chat(desk, 2) == [0x01C8]
  assert heard(desk, 2) == [#(7, "Ab Cd", Ok("over here"), 0)]
    as "a speaker in another map is named with no unit"
  let desk =
    say(desk_support.forget(desk), 2, "coming")
    |> desk_support.until(what: "player 1 hears the answer", done: fn(desk) {
      chat(desk, 1) != [] && chat(desk, 2) != []
    })
  assert heard(desk, 1) == [#(7, "Cd Ef", Ok("coming"), 0)]
  assert chat(desk, 2) == [0x01C2]

  // A line typed before the speaker leaves reaches everyone before the departure does.
  let both = [0x01C2, 0x01C8, 0x042D]
  let order = fn(desk, number) {
    desk_support.written_among(desk:, number:, ids: both)
  }
  let desk =
    say(desk_support.forget(desk), 1, "bye")
    |> leave
    |> desk_support.until(what: "both are out", done: fn(desk) {
      list.contains(order(desk, 1), 0x042D)
      && list.contains(order(desk, 2), 0x042D)
    })
  assert order(desk, 1) == [0x01C2, 0x042D]
  assert order(desk, 2) == [0x01C8, 0x042D]
}
