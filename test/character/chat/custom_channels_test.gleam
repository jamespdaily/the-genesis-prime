//// A connection's custom channel feature, one input at a time. Expected values come from these
//// places.
//// - `client-facts.toml` "opcode.0x1bc": type 18, the channel's id and name, the player's flag
////   word and the command number asked for; Zone, ZonePvP, Trade and Nexus are given neither.
//// - "opcode.0x1bf", "opcode.0x1b7" and "opcode.0x1c0": the left, flag and member list
////   messages; flags 4 and 8 stop a send ("opcode.0x1b7").
//// - "opcode.0x1d3" and `ChatLog.lua`: results 1 DoesntExist, 5 Muted, 6 Throttled; a refused
////   change is 0x1d3 with its result and line id 0, and its bytes are the ones the client's own
////   reader took whole (the proof of `0x140403850` and `0x140403c80`).
//// - "chat.zone_join_trigger" (a guess) and "0x140402cf0": the client takes channels once its
////   world is loaded and keeps them over a map change.
//// - Ten requests or lines at once and then one a second are guesses the server makes.

import genesis_prime/character/character
import genesis_prime/character/character_rule
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/custom_channels.{type Effect, type State}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/chat_channel_members
import genesis_prime/data/message/chat_channel_result.{
  DoesntExist, Muted, Throttled,
}
import genesis_prime/data/message/chat_line
import genesis_prime/link/message as link_message
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/channels/channels_rule.{
  type Channel, type Delivery, ChangeRefused, Changed, Channel, Done, FullList,
  Joined, Kicked, Left, Members, NotRun, ToEntry,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import gleam/list
import gleam/option.{None}
import support/channels_rule_support
import support/character_rule_driver_support as driver
import support/chat_support
import support/message_support
import support/number_support
import tools/owned_test

fn player() -> custom_channels.Player {
  channels_rule_support.player(1)
}

/// The service's delivery to the player's entry `number`.
fn delivered(
  state state: State,
  number number: Int,
  delivery delivery: Delivery,
) -> #(State, List(Effect)) {
  custom_channels.delivered(
    state:,
    player: player(),
    addressed: ToEntry(
      entry: channels_rule_support.entry(character: 1, on: 1, number:),
      delivery:,
    ),
  )
}

/// A character that entered the world, was sent `channels` and loaded its world.
fn holding(channels channels: List(Channel)) -> State {
  channels_rule_support.holding(character: 1, channels:)
}

fn channel(id: Int, name: String, flags flags: Int) -> Channel {
  Channel(channel_id: id, name:, number: id, flags:)
}

fn list_members(channel_id: Int) -> channel_rule.Request {
  channel_rule.ListMembers(channel_type: 18, channel_id:)
}

fn asked(
  state state: State,
  request request: channel_rule.Request,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  custom_channels.asked(state:, player: player(), request:, now_ms:)
}

/// The request numbers the effects tell the service of.
fn told_numbers(effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      custom_channels.Shell(custom_channels.TellChannels(
        message: channels_rule.FromCharacter(
          command: channels_rule.Request(number:, ..),
          ..,
        ),
        ..,
      )) -> Ok(number)
      _ -> Error(Nil)
    }
  })
}

fn logged(effects: List(Effect)) -> List(String) {
  list.filter_map(effects, fn(effect) {
    case effect {
      custom_channels.Log(text:, ..) -> Ok(text)
      custom_channels.Send(..) | custom_channels.Shell(..) -> Error(Nil)
    }
  })
}

/// The groups the effects join and leave.
fn groups(effects: List(Effect)) -> List(#(String, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      custom_channels.Shell(custom_channels.JoinGroup(channel_id:)) ->
        Ok(#("join", channel_id))
      custom_channels.Shell(custom_channels.LeaveGroup(channel_id:)) ->
        Ok(#("leave", channel_id))
      _ -> Error(Nil)
    }
  })
}

fn kick(channel_id: Int) -> channel_rule.Request {
  channel_rule.Kick(channel_type: 18, channel_id:, name: "Abe Cd")
}

pub fn a_reply_of_an_older_entry_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  // The character entered, camped and entered again, which is its second entry.
  let first = holding(channels: [])
  let #(first, _) =
    asked(
      state: first,
      request: channels_rule_support.join_request("Alpha"),
      now_ms: 0,
    )
  let #(camped, _) = custom_channels.left(state: first, player: player())
  let #(again, _) = custom_channels.entered(state: camped, player: player())
  let alpha = channel(3, "Alpha", flags: 1)
  [
    Done(number: 1, outcome: Joined(alpha)),
    FullList(channels: [alpha]),
  ]
  |> list.each(fn(delivery) {
    let #(state, effects) = delivered(state: again, number: 1, delivery:)
    assert state == again
    assert effects == []
  })
  // Its own entry's list is taken.
  let #(_, effects) =
    delivered(state: again, number: 2, delivery: FullList(channels: [alpha]))
  assert groups(effects) == [#("join", 3)]
}

/// Ten joins sent at the moment 0, none answered.
fn ten_out(state state: State) -> State {
  list.fold(number_support.counting(from: 1, count: 10), state, fn(state, n) {
    let #(state, effects) =
      asked(
        state:,
        request: channels_rule_support.join_request(name_of(n)),
        now_ms: 0,
      )
    assert told_numbers(effects) == [n]
    state
  })
}

fn name_of(number: Int) -> String {
  case number {
    1 -> "Alpha"
    2 -> "Beta"
    3 -> "Gamma"
    4 -> "Delta"
    5 -> "Eta"
    6 -> "Zeta"
    7 -> "Theta"
    8 -> "Iota"
    9 -> "Kappa"
    _ -> "Lambda"
  }
}

/// How many of ten more joins at the moment `now_ms` are sent to the service.
fn sent_of_ten(state state: State, now_ms now_ms: Int) -> Int {
  list.fold(
    number_support.counting(from: 1, count: 10),
    #(state, 0),
    fn(acc, _) {
      let #(state, effects) =
        asked(
          state: acc.0,
          request: channels_rule_support.join_request("More"),
          now_ms:,
        )
      #(state, acc.1 + list.length(told_numbers(effects)))
    },
  ).1
}

pub fn each_end_of_a_request_frees_its_place_test() -> Nil {
  use <- owned_test.run(10_000)
  let out = ten_out(state: holding(channels: []))
  // Twenty seconds on, the limit of the rate is whole again, but ten are still out.
  assert sent_of_ten(state: out, now_ms: 20_000) == 0

  // A done frees one place.
  let #(done, _) =
    delivered(state: out, number: 1, delivery: Done(number: 4, outcome: NotRun))
  assert sent_of_ten(state: done, now_ms: 20_000) == 1

  // The watch's end frees them all, once something has come from the new watch.
  let assert Ok(#(again, _)) =
    custom_channels.watch_ended(
      state: out,
      player: player(),
      watch: custom_channels.service_watch,
      end: step.Crashed,
    )
    as "the watch is the feature's"
  let #(again, _) =
    delivered(state: again, number: 2, delivery: FullList(channels: []))
  assert sent_of_ten(state: again, now_ms: 20_000) == 10

  // A camp frees them all.
  let #(camped, _) = custom_channels.left(state: out, player: player())
  let #(entered, _) = custom_channels.entered(state: camped, player: player())
  let #(entered, _) =
    delivered(state: entered, number: 2, delivery: FullList(channels: []))
  assert sent_of_ten(state: entered, now_ms: 20_000) == 10

  // A change that was not run is told as throttled; one whose service ended is told nothing.
  let #(changing, _) =
    asked(
      state: holding(channels: [channel(10, "Ten", flags: 1)]),
      request: kick(10),
      now_ms: 0,
    )
  let #(_, not_run) =
    delivered(state: changing, number: 1, delivery: Done(1, NotRun))
  assert channels_rule_support.frames(not_run)
    == [channels_rule_support.result_frame(10, 6)]
  let assert Ok(#(_, lost)) =
    custom_channels.watch_ended(
      state: changing,
      player: player(),
      watch: custom_channels.service_watch,
      end: step.Crashed,
    )
    as "the watch is the feature's"
  assert channels_rule_support.frames(lost) == []
}

pub fn replies_out_of_step_each_end_their_own_request_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [channel(10, "Ten", flags: 0), channel(11, "Eleven", flags: 0)]
  let #(state, first) =
    asked(
      state: holding(channels: held),
      request: channels_rule_support.join_request("Alpha"),
      now_ms: 0,
    )
  let #(state, second) =
    asked(state:, request: channels_rule_support.leave_request(10), now_ms: 0)
  let #(state, third) = asked(state:, request: list_members(11), now_ms: 0)
  assert [told_numbers(first), told_numbers(second), told_numbers(third)]
    == [[1], [2], [3]]

  let #(state, listed) =
    delivered(
      state:,
      number: 1,
      delivery: Done(
        number: 3,
        outcome: Members(
          channel_id: 11,
          members: [channel_rule.Listed(name: "Zed Qu", flags: 1)],
          trailing_bit: 0,
        ),
      ),
    )
  let assert [members] = channels_rule_support.frames(listed) as "one frame"
  assert chat_channel_members.decode(members.body)
    == Ok(chat_channel_members.ChatChannelMembers(
      channel_type: 18,
      channel_id: 11,
      names: ["Zed Qu"],
      member_flags: [1],
      trailing_bit: 0,
    ))

  let alpha = channel(12, "Alpha", flags: 1)
  let #(state, joined) =
    delivered(state:, number: 1, delivery: Done(1, Joined(alpha)))
  assert #(groups(joined), channels_rule_support.frames(joined))
    == #([#("join", 12)], [channels_rule_support.joined_frame(alpha)])

  let #(state, gone) =
    delivered(
      state:,
      number: 1,
      delivery: Done(2, Left(channel_id: 10, reason: 0)),
    )
  assert #(groups(gone), channels_rule_support.frames(gone))
    == #([#("leave", 10)], [channels_rule_support.left_frame(10)])

  // A change that is done writes nothing, and one that is refused its number.
  let #(state, fourth) = asked(state:, request: kick(11), now_ms: 0)
  let #(state, fifth) = asked(state:, request: kick(11), now_ms: 0)
  assert [told_numbers(fourth), told_numbers(fifth)] == [[4], [5]]
  let #(state, refused) =
    delivered(
      state:,
      number: 1,
      delivery: Done(5, ChangeRefused(channel_id: 11, result: 14)),
    )
  assert channels_rule_support.frames(refused)
    == [channels_rule_support.result_frame(11, 14)]
  let #(state, changed) =
    delivered(state:, number: 1, delivery: Done(4, Changed))
  assert channels_rule_support.frames(changed) == []
  assert logged(changed) == []

  // A number that waits for nothing, never given or already ended, writes nothing.
  [
    Done(9, NotRun),
    Done(2, Left(channel_id: 11, reason: 0)),
  ]
  |> list.each(fn(delivery) {
    let #(after, effects) = delivered(state:, number: 1, delivery:)
    assert channels_rule_support.frames(effects) == []
    assert groups(effects) == []
    assert list.length(logged(effects)) == 1
    assert after == state
  })
}

pub fn a_full_list_brings_the_client_up_to_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let ten = channel(10, "Ten", flags: 0)
  let eleven = channel(11, "Eleven", flags: 0)
  let twelve = channel(12, "Twelve", flags: 0)
  // What the list the service read holds, the groups joined and left and what is written.
  [
    #("missing", [eleven], [#("leave", 10)], [
      channels_rule_support.left_frame(10),
    ]),
    #("new", [ten, eleven, twelve], [#("join", 12)], [
      channels_rule_support.joined_frame(twelve),
    ]),
    #("changed flags", [channel(10, "Ten", flags: 1), eleven], [], [
      channels_rule_support.flags_frame(10, 1),
    ]),
    #("equal", [ten, eleven], [], []),
  ]
  |> list.each(fn(row) {
    let #(case_name, channels, expected_groups, expected_frames) = row
    let #(_, effects) =
      delivered(
        state: holding(channels: [ten, eleven]),
        number: 1,
        delivery: FullList(channels:),
      )
    assert #(case_name, groups(effects), channels_rule_support.frames(effects))
      == #(case_name, expected_groups, expected_frames)
  })
}

pub fn saved_channels_are_written_once_a_play_test() -> Nil {
  use <- owned_test.run(10_000)
  let ten = channel(10, "Ten", flags: 1)
  let #(state, _) =
    custom_channels.entered(state: custom_channels.new(), player: player())
  // Before the client has loaded its world, the group is joined and nothing is written.
  let #(state, listed) =
    delivered(state:, number: 1, delivery: FullList(channels: [ten]))
  assert #(groups(listed), channels_rule_support.frames(listed))
    == #([#("join", 10)], [])
  // After the first 0x00F2.
  let #(state, first) = custom_channels.terrain_ready(state:)
  assert channels_rule_support.frames(first)
    == [channels_rule_support.joined_frame(ten)]
  // Not after a map change.
  let #(state, second) = custom_channels.terrain_ready(state:)
  assert second == []
  // Again after a camp.
  let #(state, _) = custom_channels.left(state:, player: player())
  let #(state, _) = custom_channels.entered(state:, player: player())
  let #(state, _) =
    delivered(state:, number: 2, delivery: FullList(channels: [ten]))
  let #(_, third) = custom_channels.terrain_ready(state:)
  assert channels_rule_support.frames(third)
    == [channels_rule_support.joined_frame(ten)]
}

pub fn a_joined_channel_carries_its_flags_and_number_test() -> Nil {
  use <- owned_test.run(10_000)
  let prime = Channel(channel_id: 77, name: "Prime", number: 3, flags: 1)
  let #(state, _) =
    asked(
      state: holding(channels: []),
      request: channels_rule_support.join_request("Prime"),
      now_ms: 0,
    )
  let #(_, effects) =
    delivered(state:, number: 1, delivery: Done(1, Joined(prime)))
  let assert [custom] = channels_rule_support.frames(effects) as "one frame"
  assert chat_channel_joined.decode(custom.body)
    == Ok(chat_channel_joined.ChatChannelJoined(
      channel_type: 18,
      channel_id: 77,
      name: "Prime",
      unread_4: 0,
      flags: 1,
      command_number: 3,
    ))

  // A channel the server joins at world entry carries neither.
  [
    chat_channel.Zone,
    chat_channel.ZonePvP,
    chat_channel.Trade,
    chat_channel.Nexus,
  ]
  |> list.each(fn(channel_type) {
    let assert Ok(joined) =
      chat_channel_joined.decode(chat.joined_frame(channel_type).body)
      as "the message decodes"
    assert #(channel_type, joined.flags, joined.command_number)
      == #(channel_type, 0, 0)
  })
}

pub fn a_custom_channel_line_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    holding(channels: [
      channel(10, "Ten", flags: 0),
      channel(11, "Eleven", flags: 0),
      channel(12, "Muted", flags: 4),
      channel(13, "Stopped", flags: 8),
    ])
  let verdict = fn(channel_id) {
    custom_channels.may_say(state:, channel_id:, now_ms: 0).1
  }
  [
    #("not held", 9, Error(DoesntExist)),
    #("muted", 12, Error(Muted)),
    #("muted by the other bit", 13, Error(Muted)),
    #("held", 10, Ok(Nil)),
  ]
  |> list.each(fn(row) {
    let #(case_name, channel_id, expected) = row
    assert #(case_name, verdict(channel_id)) == #(case_name, expected)
  })

  // Ten lines at once over two channels are taken, and the eleventh is not.
  let #(state, verdicts) =
    list.fold(
      number_support.counting(from: 0, count: 11),
      #(state, []),
      fn(acc, n) {
        let channel_id = case n % 2 {
          0 -> 10
          _ -> 11
        }
        let #(state, verdict) =
          custom_channels.may_say(state: acc.0, channel_id:, now_ms: 0)
        #(state, [verdict, ..acc.1])
      },
    )
  assert list.reverse(verdicts)
    == list.append(list.repeat(Ok(Nil), 10), [Error(Throttled)])
  // A second later one more is.
  assert custom_channels.may_say(state:, channel_id: 10, now_ms: 1000).1
    == Ok(Nil)
}

pub fn two_held_channels_each_show_their_own_lines_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    holding(channels: [
      channel(10, "Ten", flags: 0),
      channel(11, "Eleven", flags: 0),
    ])
  assert custom_channels.hears(state:, channel_id: 10)
  assert custom_channels.hears(state:, channel_id: 11)
  assert !custom_channels.hears(state:, channel_id: 12)
  // Each line is written with the id of the channel it was said on.
  let listener = chat_support.in_zone()
  [10, 11]
  |> list.each(fn(channel_id) {
    let line =
      chat_tell.Line(
        channel_type: chat_channel.Custom,
        channel_id:,
        text: [0x68, 0x69],
        formats: [],
      )
    let #(_, effects) =
      chat.told(
        chat: listener,
        tell: chat_tell.RealmLine(speaker: chat_support.other_player(), line:),
      )
    let assert [chat.Send(written)] = effects as "one line written"
    let assert Ok(shown) = chat_line.decode(written.body) as "the line decodes"
    assert #(shown.channel_type, shown.channel_id, shown.text)
      == #(18, channel_id, [0x68, 0x69])
  })
}

pub fn too_many_channel_requests_are_held_back_test() -> Nil {
  use <- owned_test.run(10_000)
  // Ten requests at once, each answered, so none waits.
  let spent =
    list.fold(
      number_support.counting(from: 1, count: 10),
      holding(channels: [channel(10, "Ten", flags: 0)]),
      fn(state, n) {
        let #(state, effects) =
          asked(state:, request: list_members(10), now_ms: 0)
        assert told_numbers(effects) == [n]
        delivered(state:, number: 1, delivery: Done(n, NotRun)).0
      },
    )
  // What is asked, what is written and whether only a log is left.
  [
    #(
      "join",
      channels_rule_support.join_request("Alpha"),
      [channels_rule_support.refused_frame("Alpha", 6)],
      0,
    ),
    #("leave", channels_rule_support.leave_request(10), [], 1),
    #("list", list_members(10), [], 1),
    #("change", kick(10), [channels_rule_support.result_frame(10, 6)], 0),
  ]
  |> list.each(fn(row) {
    let #(case_name, request, written, logs) = row
    let #(_, effects) = asked(state: spent, request:, now_ms: 0)
    assert #(case_name, told_numbers(effects)) == #(case_name, [])
    assert #(case_name, channels_rule_support.frames(effects))
      == #(case_name, written)
    assert #(case_name, list.length(logged(effects))) == #(case_name, logs)
  })
  // A second later one more is sent.
  let #(_, effects) =
    asked(
      state: spent,
      request: channels_rule_support.join_request("Alpha"),
      now_ms: 1000,
    )
  assert told_numbers(effects) == [11]
}

pub fn a_refused_moderation_is_written_as_the_client_reads_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = holding(channels: [channel(77, "Prime", flags: 1)])
  // Type 18, channel 77, the result and line 0.
  [
    #(1, "12 40 13 00 00 00 00 00 00 40 00 00 00"),
    #(3, "12 40 13 00 00 00 00 00 00 c0 00 00 00"),
    #(6, "12 40 13 00 00 00 00 00 00 80 01 00 00"),
    #(14, "12 40 13 00 00 00 00 00 00 80 03 00 00"),
    #(18, "12 40 13 00 00 00 00 00 00 80 04 00 00"),
    #(20, "12 40 13 00 00 00 00 00 00 00 05 00 00"),
  ]
  |> list.each(fn(row) {
    let #(result, body) = row
    let #(state, _) = asked(state: held, request: kick(77), now_ms: 0)
    // 6 is a change that was not run.
    let outcome = case result {
      6 -> NotRun
      _ -> ChangeRefused(channel_id: 77, result:)
    }
    let #(_, effects) = delivered(state:, number: 1, delivery: Done(1, outcome))
    assert #(result, channels_rule_support.frames(effects))
      == #(result, [Frame(message_id: 0x01D3, body: message_support.hex(body))])
  })
  // 0x1bf with reason 1, kicked.
  let #(_, effects) =
    delivered(state: held, number: 1, delivery: Kicked(channel_id: 77))
  assert channels_rule_support.frames(effects)
    == [
      Frame(
        message_id: 0x01BF,
        body: message_support.hex("12 40 13 00 00 00 00 00 00 40"),
      ),
    ]
}

/// The service's world of characters 1 and 2, and the feature of character 2 holding the
/// channels 10 and 11.
fn two_characters() -> #(channels_rule.State, State) {
  #(
    channels_rule_support.world(characters: [1, 2], memberships: []),
    channels_rule_support.holding(character: 2, channels: [
      channel(10, "Ten", flags: 0),
      channel(11, "Eleven", flags: 0),
    ]),
  )
}

fn abe(muted muted: Bool) -> store.ChatMember {
  store.ChatMember(
    ..channels_rule_support.member(2, owner: False),
    is_muted: muted,
  )
}

pub fn a_kicked_player_leaves_the_channel_and_hears_no_more_lines_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(world, held) = two_characters()
  let #(asked_of_store, sent) =
    channels_rule_support.changed(
      state: world,
      character: 1,
      request: kick(10),
      answer: store.ChatKicked(target: abe(False), new_owner: None),
    )
  let assert store.KickChatMember(..) = asked_of_store as "the kick is asked"
  let #(kicked, effects) =
    channels_rule_support.took(state: held, character: 2, sent:)
  // The kick's line, while the channel is held, then the kick.
  assert channels_rule_support.frames(effects)
    == [
      channels_rule_support.action_frame(10, "Zed Qu", "Abe Cd", 6),
      Frame(
        message_id: 0x01BF,
        body: message_support.hex("12 80 02 00 00 00 00 00 00 40"),
      ),
    ]
  assert groups(effects) == [#("leave", 10)]
  assert custom_channels.may_say(state: kicked, channel_id: 10, now_ms: 0).1
    == Error(DoesntExist)
  assert custom_channels.may_say(state: kicked, channel_id: 11, now_ms: 0).1
    == Ok(Nil)

  // A kick from a channel that is not held does nothing.
  let #(after, effects) =
    custom_channels.delivered(
      state: kicked,
      player: channels_rule_support.player(2),
      addressed: ToEntry(
        entry: channels_rule_support.own(2),
        delivery: Kicked(channel_id: 10),
      ),
    )
  assert #(after, effects) == #(kicked, [])
}

pub fn a_mute_silences_a_player_until_it_is_lifted_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(world, held) = two_characters()
  let mute = fn(on) {
    channel_rule.SetMute(channel_type: 18, channel_id: 10, name: "Abe Cd", on:)
  }
  let after = fn(state, on) {
    let #(_, sent) =
      channels_rule_support.changed(
        state: world,
        character: 1,
        request: mute(on),
        answer: store.ChatMemberChanged(target: abe(on)),
      )
    channels_rule_support.took(state:, character: 2, sent:)
  }
  let said = fn(state, channel_id) {
    custom_channels.may_say(state:, channel_id:, now_ms: 0).1
  }
  let #(muted, effects) = after(held, True)
  assert channels_rule_support.frames(effects)
    == [
      channels_rule_support.action_frame(10, "Zed Qu", "Abe Cd", 4),
      channels_rule_support.flags_frame(10, 4),
    ]
  assert said(muted, 10) == Error(Muted)
  assert said(muted, 11) == Ok(Nil) as "another channel is not touched"
  let #(heard, effects) = after(muted, False)
  assert channels_rule_support.frames(effects)
    == [
      channels_rule_support.action_frame(10, "Zed Qu", "Abe Cd", 5),
      channels_rule_support.flags_frame(10, 0),
    ]
  assert said(heard, 10) == Ok(Nil)
}

/// The character's rule for a player who holds `channels`, given `messages`: what the last one
/// makes it do to the channel's group and write to the client, in order.
fn done_by_the_character(
  channels channels: List(Channel),
  messages messages: List(character_message.Message),
) -> List(Act) {
  let #(state, rules, _) = driver.a_chatter()
  let state = character.State(..state, channels: holding(channels:))
  let #(before, last) = list.split(messages, list.length(messages) - 1)
  let #(state, _) = driver.steps(state:, rules:, messages: before)
  let #(_, outs) = driver.steps(state:, rules:, messages: last)
  list.flat_map(outs, fn(out) {
    case out {
      character_rule.Channelled(effect: custom_channels.JoinGroup(channel_id:)) -> [
        JoinsGroup(channel_id),
      ]
      character_rule.Channelled(effect: custom_channels.LeaveGroup(channel_id:)) -> [
        LeavesGroup(channel_id),
      ]
      character_rule.ToLink(message: link_message.Frames(frames:)) ->
        list.map(frames, Writes)
      _ -> []
    }
  })
}

type Act {
  JoinsGroup(channel_id: Int)
  LeavesGroup(channel_id: Int)
  Writes(frame: Frame)
}

pub fn a_character_is_in_a_channels_group_before_its_client_reads_that_it_joined_test() -> Nil {
  use <- owned_test.run(10_000)
  // A line goes to the connections in the group at that moment: a client that reads its 0x01BC
  // while its connection is not in the group misses a line said then, for good.
  let #(state, rules, _) = driver.a_chatter()
  let delivered = fn(delivery) {
    character_message.ChannelDelivered(addressed: ToEntry(
      entry: channels_rule.Entry(
        character: state.character_id,
        connection: rules.connection,
        number: 1,
      ),
      delivery:,
    ))
  }
  let alpha = channel(5, "Alpha", flags: 0)
  let ten = channel(10, "Ten", flags: 0)
  let join =
    character_message.ChannelAsked(request: channels_rule_support.join_request(
      "Alpha",
    ))
  let leave =
    character_message.ChannelAsked(request: channel_rule.Leave(
      channel_type: 18,
      channel_id: 10,
    ))
  let line =
    character_message.Told(tell: chat_tell.RealmLine(
      speaker: chat_support.other_player(),
      line: chat_tell.Line(
        channel_type: chat_channel.Custom,
        channel_id: 10,
        text: bit_stream.utf16_units("Hi"),
        formats: [],
      ),
    ))
  assert done_by_the_character(channels: [], messages: [
      join,
      delivered(Done(1, Joined(alpha))),
    ])
    == [JoinsGroup(5), Writes(channels_rule_support.joined_frame(alpha))]
    as "the join's own answer"
  assert done_by_the_character(channels: [ten], messages: [
      delivered(FullList([ten, alpha])),
    ])
    == [JoinsGroup(5), Writes(channels_rule_support.joined_frame(alpha))]
    as "a channel the service's list adds"
  // A leave: a line told before the group was left may still be in the mailbox behind it.
  let left = [leave, delivered(Done(1, Left(10, 0)))]
  assert done_by_the_character(channels: [ten], messages: left)
    == [LeavesGroup(10), Writes(channels_rule_support.left_frame(10))]
  assert list.length(done_by_the_character(channels: [ten], messages: [line]))
    == 1
    as "the control: the line is written while the channel is held"
  assert done_by_the_character(
      channels: [ten],
      messages: list.append(left, [line]),
    )
    == []
    as "no line follows the left message"
}
