//// The channels service's rule, one input at a time. Expected values come from these places.
//// - The client's ChatChannelResult numbers (`client-facts.toml` "opcode.0x1bb", `ChatLog.lua`
////   lines 140-148): 2 BadPassword, 12 AlreadyMember, 13 BadName, 18 InvalidPasswordText,
////   23 TooManyCustomChannels. A refused join is told in message 0x1bb with that number.
//// - The client's passed ownership: action 1 of message 0x1b5 (`client-facts.toml`
////   "opcode.0x1b5"), and the owner's flag 1 (`opcode.0x1b7`).
//// - The times of 5 s, to settle again and for a request to be too old, are guesses the server
////   makes.
//// - The client's actions of 0x1b5 (`lua.ChatSystemLib.ChatChannelAction`: 1 PassOwner, 4 Muted,
////   6 Kicked), and that a member who entered after a write is read it by its own settle.

import genesis_prime/character/chat/custom_channels
import genesis_prime/data/message/chat_channel_left
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/channels/channels_rule.{
  type State, Absent, Changed, Channel, Done, FullList, JoinRefused, NotRun,
  Request, ToMembers, Uncertain, Unhandled,
}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/channels_rule_support.{type Stepped}
import tools/owned_test

fn request(
  state state: State,
  ms ms: Int,
  character character: Int,
  number number: Int,
  request request: channel_rule.Request,
) -> Stepped {
  channels_rule_support.told(
    state:,
    ms:,
    entry: channels_rule_support.own(character),
    command: Request(number:, request:, sent_ms: ms),
  )
}

/// A change of channel 10, naming the character 2.
fn change_of(kind: String) -> channel_rule.Request {
  let name = "Abe Cd"
  case kind {
    "kick" -> channel_rule.Kick(channel_type: 18, channel_id: 10, name:)
    "pass" -> channel_rule.PassOwner(channel_type: 18, channel_id: 10, name:)
    "moderator" ->
      channel_rule.SetModerator(
        channel_type: 18,
        channel_id: 10,
        name:,
        on: True,
      )
    "mute" ->
      channel_rule.SetMute(channel_type: 18, channel_id: 10, name:, on: True)
    "password" ->
      channel_rule.SetPassword(channel_type: 18, channel_id: 10, password: "pw")
    _ -> panic as { "no change is named " <> kind }
  }
}

pub fn entries_that_arrive_together_make_one_settle_test() -> Nil {
  use <- owned_test.run(10_000)
  let first = channels_rule_support.own(1)
  let second = channels_rule_support.own(2)
  let one =
    channels_rule_support.enter(
      state: channels_rule_support.new(),
      entry: first,
      name: "Zed Qu",
    )
  let two =
    channels_rule_support.enter(state: one.state, entry: second, name: "Abe Cd")
  // One timer of 0 ms for both, and no ask before it fires.
  let assert [#(timer, 0)] = channels_rule_support.timers(one) as "one timer"
  assert channels_rule_support.timers(two) == []
  assert #(one.ask, two.ask) == #(None, None)

  let settling = channels_rule_support.fired(state: two.state, ms: 0, timer:)
  let assert store.SettleChatChannels(character_ids:, channel_ids: []) =
    channels_rule_support.asked(settling)
    as "one settle"
  assert list.sort(
      list.map(character_ids, store.character_id_number),
      int.compare,
    )
    == [1, 2]

  let answer =
    channels_rule_support.answered(
      state: settling.state,
      ms: 1,
      ask: channels_rule_support.ask_id(settling),
      outcome: channels_rule_support.settled(
        epoch: 1,
        memberships: [
          channels_rule_support.place(
            character: 1,
            channel: 10,
            name: "One",
            owner: True,
            number: 1,
          ),
          channels_rule_support.place(
            character: 2,
            channel: 20,
            name: "Two",
            owner: True,
            number: 1,
          ),
          channels_rule_support.place(
            character: 2,
            channel: 10,
            name: "One",
            owner: False,
            number: 2,
          ),
        ],
        owners: [],
      ),
    )
  // Each connection is sent its own channels, in the order the store gave them.
  let sent = channels_rule_support.sends(answer.effects)
  assert list.length(sent) == 2
  assert list.contains(
    sent,
    channels_rule_support.to(
      entry: first,
      delivery: FullList([
        Channel(channel_id: 10, name: "One", number: 1, flags: 1),
      ]),
    ),
  )
  assert list.contains(
    sent,
    channels_rule_support.to(
      entry: second,
      delivery: FullList([
        Channel(channel_id: 20, name: "Two", number: 1, flags: 1),
        Channel(channel_id: 10, name: "One", number: 2, flags: 0),
      ]),
    ),
  )
}

pub fn a_failed_settle_warns_and_retries_after_five_seconds_test() -> Nil {
  use <- owned_test.run(10_000)
  let entry = channels_rule_support.own(1)
  let entered =
    channels_rule_support.enter(
      state: channels_rule_support.new(),
      entry:,
      name: "Zed Qu",
    )
  let assert [#(timer, 0)] = channels_rule_support.timers(entered) as "a timer"
  let settling =
    channels_rule_support.fired(state: entered.state, ms: 0, timer:)
  let failed =
    channels_rule_support.answered(
      state: settling.state,
      ms: 10,
      ask: channels_rule_support.ask_id(settling),
      outcome: step.NoAnswerInTime,
    )
  assert channels_rule_support.logs(failed.effects)
    == [#(step.LogWarning, "the channels service could not settle")]
  let assert [#(retry, 5000)] = channels_rule_support.timers(failed)
    as "a retry in 5 s"

  // Nothing is asked and each request is not run.
  let meanwhile =
    request(
      state: failed.state,
      ms: 20,
      character: 1,
      number: 1,
      request: channels_rule_support.join_request("Alpha"),
    )
  assert meanwhile.ask == None
  assert channels_rule_support.sends(meanwhile.effects)
    == [
      channels_rule_support.to(
        entry:,
        delivery: Done(number: 1, outcome: NotRun),
      ),
    ]

  let again =
    channels_rule_support.fired(state: meanwhile.state, ms: 5010, timer: retry)
  let assert store.SettleChatChannels(..) = channels_rule_support.asked(again)
    as "the settle again"
  let done =
    channels_rule_support.answered(
      state: again.state,
      ms: 5011,
      ask: channels_rule_support.ask_id(again),
      outcome: channels_rule_support.settled(
        epoch: 2,
        memberships: [],
        owners: [],
      ),
    )
  assert channels_rule_support.sends(done.effects)
    == [channels_rule_support.to(entry:, delivery: FullList([]))]
}

pub fn an_uncertain_write_is_settled_and_never_repeated_test() -> Nil {
  use <- owned_test.run(10_000)
  // The request, what the store's ask for it came to and the channels whose owner the settle
  // reads.
  [
    #(
      "join",
      channels_rule_support.join_request("Alpha"),
      step.NoAnswerInTime,
      [],
    ),
    #("leave", channels_rule_support.leave_request(10), step.EndedBeforeAnswer, [
      10,
    ]),
    #(
      "stale",
      channels_rule_support.join_request("Alpha"),
      channels_rule_support.chat(store.ChatStale),
      [],
    ),
    #("kick", change_of("kick"), step.NoAnswerInTime, [10]),
    #("pass", change_of("pass"), step.EndedBeforeAnswer, [10]),
    #("moderator", change_of("moderator"), step.NoAnswerInTime, []),
    #(
      "mute",
      change_of("mute"),
      channels_rule_support.chat(store.ChatStale),
      [],
    ),
    #("password", change_of("password"), step.NoAnswerInTime, []),
  ]
  |> list.each(fn(row) {
    let #(case_name, asked, outcome, doubted) = row
    let entry = channels_rule_support.own(1)
    let state = channels_rule_support.world(characters: [1], memberships: [])
    let written =
      request(state:, ms: 100, character: 1, number: 7, request: asked)
    let unknown =
      channels_rule_support.answered(
        state: written.state,
        ms: 200,
        ask: channels_rule_support.ask_id(written),
        outcome:,
      )
    assert #(case_name, channels_rule_support.asked(unknown))
      == #(
        case_name,
        store.SettleChatChannels(
          character_ids: [store.character_id(1)],
          channel_ids: doubted,
        ),
      )
    assert #(case_name, channels_rule_support.logs(unknown.effects))
      == #(case_name, [
        #(
          step.LogWarning,
          "the channels service does not know whether a write committed",
        ),
      ])
    // Nothing is sent for the request until the settle has answered.
    assert #(case_name, channels_rule_support.sends(unknown.effects))
      == #(case_name, [])
    let done =
      channels_rule_support.answered(
        state: unknown.state,
        ms: 300,
        ask: channels_rule_support.ask_id(unknown),
        outcome: channels_rule_support.settled(
          epoch: 2,
          memberships: [],
          owners: [],
        ),
      )
    assert #(case_name, channels_rule_support.sends(done.effects))
      == #(case_name, [
        channels_rule_support.to(entry:, delivery: FullList([])),
        channels_rule_support.to(
          entry:,
          delivery: Done(number: 7, outcome: Uncertain),
        ),
      ])
    assert #(case_name, done.ask) == #(case_name, None)
  })
}

pub fn an_uncertain_leave_tells_the_present_owner_its_flags_test() -> Nil {
  use <- owned_test.run(10_000)
  // Whether the leaver camps before the settle answers.
  [#("leaver in the world", False), #("leaver camped first", True)]
  |> list.each(fn(row) {
    let #(case_name, camps) = row
    let leaver = channels_rule_support.own(1)
    let other = channels_rule_support.own(2)
    let state = channels_rule_support.world(characters: [1, 2], memberships: [])
    let written =
      request(
        state:,
        ms: 100,
        character: 1,
        number: 1,
        request: channels_rule_support.leave_request(10),
      )
    let unknown =
      channels_rule_support.answered(
        state: written.state,
        ms: 200,
        ask: channels_rule_support.ask_id(written),
        outcome: step.NoAnswerInTime,
      )
    // The settle fails, and the leaver camps while the retry waits.
    let failed =
      channels_rule_support.answered(
        state: unknown.state,
        ms: 300,
        ask: channels_rule_support.ask_id(unknown),
        outcome: step.NotRunning,
      )
    let assert [#(retry, 5000)] = channels_rule_support.timers(failed)
      as "a retry"
    let state = case camps {
      True ->
        channels_rule_support.told(
          state: failed.state,
          ms: 400,
          entry: leaver,
          command: Absent,
        ).state
      False -> failed.state
    }
    let again = channels_rule_support.fired(state:, ms: 5300, timer: retry)
    let assert store.SettleChatChannels(channel_ids: [10], ..) =
      channels_rule_support.asked(again)
      as "the channel's owner is read"
    let done =
      channels_rule_support.answered(
        state: again.state,
        ms: 5301,
        ask: channels_rule_support.ask_id(again),
        outcome: channels_rule_support.settled(
          epoch: 3,
          memberships: [],
          owners: [channels_rule_support.owner(channel: 10, character: 2)],
        ),
      )
    let flags =
      channels_rule_support.to(
        entry: other,
        delivery: channels_rule.Flags(channel_id: 10, flags: 1),
      )
    let sent = channels_rule_support.sends(done.effects)
    assert #(case_name, list.contains(sent, flags)) == #(case_name, True)
    let told_leaver =
      list.filter(sent, fn(one) { one.0 == step.Connection(ConnectionId(1)) })
    case camps {
      True -> {
        assert #(case_name, told_leaver) == #(case_name, [])
      }
      False -> {
        assert #(case_name, told_leaver)
          == #(case_name, [
            channels_rule_support.to(entry: leaver, delivery: FullList([])),
            channels_rule_support.to(
              entry: leaver,
              delivery: Done(number: 1, outcome: Uncertain),
            ),
          ])
      }
    }
  })
}

pub fn a_request_five_seconds_old_is_not_run_test() -> Nil {
  use <- owned_test.run(10_000)
  let entry = channels_rule_support.own(1)
  let state = channels_rule_support.world(characters: [1], memberships: [])
  let sent_at = fn(age) {
    channels_rule_support.told(
      state:,
      ms: 10_000,
      entry:,
      command: Request(
        number: 1,
        request: channels_rule_support.join_request("Alpha"),
        sent_ms: 10_000 - age,
      ),
    )
  }
  let old = sent_at(5001)
  assert old.ask == None
  assert channels_rule_support.sends(old.effects)
    == [
      channels_rule_support.to(
        entry:,
        delivery: Done(number: 1, outcome: NotRun),
      ),
    ]
  let assert store.JoinChatChannel(..) =
    channels_rule_support.asked(sent_at(5000))
    as "a request 5 s old is run"
  let kick_at = fn(age) {
    channels_rule_support.told(
      state:,
      ms: 10_000,
      entry:,
      command: Request(
        number: 2,
        request: change_of("kick"),
        sent_ms: 10_000 - age,
      ),
    )
  }
  let old = kick_at(5001)
  assert old.ask == None
  assert channels_rule_support.sends(old.effects)
    == [
      channels_rule_support.to(
        entry:,
        delivery: Done(number: 2, outcome: NotRun),
      ),
    ]
  let assert store.KickChatMember(..) =
    channels_rule_support.asked(kick_at(5000))
    as "a kick 5 s old is run"
  Nil
}

pub fn a_message_of_an_older_entry_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The character is on its third entry of connection 5.
  let held = channels_rule_support.entry(character: 1, on: 5, number: 3)
  let entered =
    channels_rule_support.enter(
      state: channels_rule_support.new(),
      entry: held,
      name: "Zed Qu",
    )
  let assert [#(timer, _)] = channels_rule_support.timers(entered) as "a timer"
  let settling =
    channels_rule_support.fired(state: entered.state, ms: 0, timer:)
  let state =
    channels_rule_support.answered(
      state: settling.state,
      ms: 0,
      ask: channels_rule_support.ask_id(settling),
      outcome: channels_rule_support.settled(
        epoch: 1,
        memberships: [],
        owners: [],
      ),
    ).state
  [
    #("older connection", channels_rule_support.entry(1, 4, 9)),
    #("same connection", channels_rule_support.entry(1, 5, 2)),
  ]
  |> list.each(fn(older) {
    let #(which, entry) = older
    [
      #("enter", channels_rule.Enter(name: "Zed Qu")),
      #("absent", Absent),
      #(
        "request",
        Request(
          number: 1,
          request: channels_rule_support.join_request("Alpha"),
          sent_ms: 100,
        ),
      ),
    ]
    |> list.each(fn(row) {
      let #(case_name, command) = row
      let label = which <> ", " <> case_name
      let stepped =
        channels_rule_support.told(state:, ms: 100, entry:, command:)
      assert #(label, stepped.state == state) == #(label, True)
      assert #(label, stepped.ask) == #(label, None)
      assert #(label, channels_rule_support.sends(stepped.effects))
        == #(label, [])
    })
  })
  // The held entry is still the character's.
  let present =
    channels_rule_support.told(
      state:,
      ms: 100,
      entry: held,
      command: Request(
        number: 1,
        request: channels_rule_support.join_request("Alpha"),
        sent_ms: 100,
      ),
    )
  let assert store.JoinChatChannel(..) = channels_rule_support.asked(present)
    as "the present entry is asked for"
  Nil
}

fn feature_holding(
  character character: Int,
  channel channel_id: Int,
) -> custom_channels.State {
  channels_rule_support.holding(character:, channels: [
    Channel(channel_id:, name: "One", number: 1, flags: 0),
  ])
}

pub fn a_leaver_drops_the_passed_ownership_notice_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = channels_rule_support.world(characters: [1, 2], memberships: [])
  let written =
    request(
      state:,
      ms: 100,
      character: 1,
      number: 1,
      request: channels_rule_support.leave_request(10),
    )
  let done =
    channels_rule_support.answered(
      state: written.state,
      ms: 200,
      ask: channels_rule_support.ask_id(written),
      outcome: channels_rule_support.chat(
        store.ChatLeft(
          new_owner: Some(channels_rule_support.member(2, owner: True)),
        ),
      ),
    )
  let notice =
    ToMembers(channel_id: 10, actor: "Zed Qu", acted_on: "Abe Cd", action: 1)
  let left =
    channels_rule_support.to(
      entry: channels_rule_support.own(1),
      delivery: Done(
        number: 1,
        outcome: channels_rule.Left(channel_id: 10, reason: 0),
      ),
    )
  // "Left" goes to the leaver before the notice goes to the channel's group.
  assert channels_rule_support.sends(done.effects)
    == [
      left,
      #(step.CustomChannel(10), notice),
      channels_rule_support.to(
        entry: channels_rule_support.own(2),
        delivery: channels_rule.Flags(channel_id: 10, flags: 1),
      ),
    ]
  // So the leaver's connection, which takes them in that order, holds the channel no more
  // when the notice comes, and writes only that it left. One who stays writes the notice.
  let player = channels_rule_support.player(1)
  let #(leaver, _) =
    custom_channels.asked(
      state: feature_holding(character: 1, channel: 10),
      player:,
      request: channels_rule_support.leave_request(10),
      now_ms: 100,
    )
  let #(leaver, gone) =
    custom_channels.delivered(state: leaver, player:, addressed: left.1)
  let #(_, after) =
    custom_channels.delivered(state: leaver, player:, addressed: notice)
  let assert [leaving] = channels_rule_support.frames(gone)
    as "the left message"
  assert leaving.message_id == chat_channel_left.message_id
  assert channels_rule_support.frames(after) == []
  let #(_, staying) =
    custom_channels.delivered(
      state: feature_holding(character: 2, channel: 10),
      player: channels_rule_support.player(2),
      addressed: notice,
    )
  let assert [action] = channels_rule_support.frames(staying) as "the notice"
  assert action.message_id == 0x01B5
}

pub fn each_refused_join_tells_its_result_test() -> Nil {
  use <- owned_test.run(10_000)
  let refused = fn(refusal) { Some(store.ChatRefused(refusal:)) }
  // The result the client is told, the join, and the store's answer to it, or none when the
  // store is not asked.
  [
    #(
      2,
      channels_rule_support.join_request("Alpha"),
      refused(store.WrongChatPassword),
    ),
    #(
      12,
      channels_rule_support.join_request("Alpha"),
      refused(store.AlreadyChatMember),
    ),
    #(13, channels_rule_support.join_request("two words"), None),
    #(
      18,
      channel_rule.Join(
        channel_type: 18,
        name: "Alpha",
        password: string.repeat("p", 21),
        number: 0,
      ),
      None,
    ),
    #(
      23,
      channels_rule_support.join_request("Alpha"),
      refused(store.TooManyChatChannels),
    ),
  ]
  |> list.each(fn(row) {
    let #(result, asked, answer) = row
    let assert channel_rule.Join(name:, ..) = asked as "a join"
    let state = channels_rule_support.world(characters: [1], memberships: [])
    let taken =
      request(state:, ms: 100, character: 1, number: 1, request: asked)
    let ended = case answer {
      None -> {
        assert #(result, taken.ask) == #(result, None)
        taken
      }
      Some(answer) ->
        channels_rule_support.answered(
          state: taken.state,
          ms: 101,
          ask: channels_rule_support.ask_id(taken),
          outcome: channels_rule_support.chat(answer),
        )
    }
    let delivery =
      channels_rule_support.to(
        entry: channels_rule_support.own(1),
        delivery: Done(number: 1, outcome: JoinRefused(name:, result:)),
      )
    assert #(result, channels_rule_support.sends(ended.effects))
      == #(result, [delivery])

    // The connection tells it in 0x1bb.
    let player = channels_rule_support.player(1)
    let feature = channels_rule_support.holding(character: 1, channels: [])
    let #(feature, _) =
      custom_channels.asked(
        state: feature,
        player:,
        request: asked,
        now_ms: 100,
      )
    let #(_, effects) =
      custom_channels.delivered(state: feature, player:, addressed: delivery.1)
    let assert [sent] = channels_rule_support.frames(effects) as "one frame"
    assert #(result, sent)
      == #(result, channels_rule_support.refused_frame(name, result))
  })

  // A join of a type the server does not build is answered with nothing.
  let state = channels_rule_support.world(characters: [1], memberships: [])
  let other =
    request(
      state:,
      ms: 100,
      character: 1,
      number: 1,
      request: channel_rule.Join(
        channel_type: 11,
        name: "Alpha",
        password: "",
        number: 0,
      ),
    )
  assert other.ask == None
  assert channels_rule_support.logs(other.effects)
    == [
      #(step.LogInfo, "unhandled: a request of a chat channel of type 11"),
    ]
  assert channels_rule_support.sends(other.effects)
    == [
      channels_rule_support.to(
        entry: channels_rule_support.own(1),
        delivery: Done(number: 1, outcome: Unhandled),
      ),
    ]
}

/// Whether the bytes of `text` are anywhere in `value`: every text in a term is a binary, which
/// the runtime's external form holds as its bytes.
fn holds(value: a, text: String) -> Bool {
  list.length(split(external_form(value), bit_array.from_string(text))) > 1
}

@external(erlang, "erlang", "term_to_binary")
fn external_form(value: a) -> BitArray

@external(erlang, "binary", "split")
fn split(subject: BitArray, pattern: BitArray) -> List(BitArray)

pub fn a_new_password_is_in_no_message_and_no_log_test() -> Nil {
  use <- owned_test.run(10_000)
  let secret = "hunter2"
  let asked =
    channel_rule.SetPassword(channel_type: 18, channel_id: 10, password: secret)
  let unknown = "the channels service does not know whether a write committed"
  // What the store's ask came to.
  [
    #("done", channels_rule_support.chat(store.ChatDone)),
    #(
      "refused",
      channels_rule_support.chat(store.ChatRefused(store.ChatNoPermission)),
    ),
    #("stale", channels_rule_support.chat(store.ChatStale)),
    #("unknown commit", step.NoAnswerInTime),
    #(
      "an answer the request cannot get",
      channels_rule_support.chat(store.ChatLeft(None)),
    ),
  ]
  |> list.each(fn(row) {
    let #(case_name, outcome) = row
    let state = channels_rule_support.world(characters: [1], memberships: [])
    let taken =
      request(state:, ms: 100, character: 1, number: 1, request: asked)
    // The store is the one that is given it.
    assert #(case_name, channels_rule_support.asked(taken))
      == #(
        case_name,
        store.SetChatPassword(
          epoch: 1,
          character_id: store.character_id(1),
          channel_id: 10,
          password: Some(secret),
        ),
      )
    let ended =
      channels_rule_support.answered(
        state: taken.state,
        ms: 101,
        ask: channels_rule_support.ask_id(taken),
        outcome:,
      )
    assert #(case_name, holds(taken.ask, secret)) == #(case_name, True)
      as "the search finds the password where it is"
    assert #(case_name, holds(#(ended.state, ended.effects, ended.ask), secret))
      == #(case_name, False)
    case case_name {
      "unknown commit" -> {
        assert list.any(channels_rule_support.logs(ended.effects), fn(line) {
          line.1 == unknown
        })
        Nil
      }
      _ -> Nil
    }
  })
}

pub fn an_offline_target_is_changed_and_the_members_are_told_test() -> Nil {
  use <- owned_test.run(10_000)
  // Character 2, the target, is not in the world.
  let target = fn(owner, muted) {
    store.ChatMember(..channels_rule_support.member(2, owner:), is_muted: muted)
  }
  let done =
    channels_rule_support.to(
      entry: channels_rule_support.own(1),
      delivery: Done(number: 1, outcome: Changed),
    )
  let line = fn(action) {
    #(
      step.CustomChannel(10),
      ToMembers(channel_id: 10, actor: "Zed Qu", acted_on: "Abe Cd", action:),
    )
  }
  let own_flags =
    channels_rule_support.to(
      entry: channels_rule_support.own(1),
      delivery: channels_rule.Flags(channel_id: 10, flags: 0),
    )
  [
    #(
      "kick",
      change_of("kick"),
      store.ChatKicked(target: target(False, False), new_owner: None),
      [line(6), done],
    ),
    #(
      "mute",
      change_of("mute"),
      store.ChatMemberChanged(target: target(False, True)),
      [line(4), done],
    ),
    #(
      "pass",
      change_of("pass"),
      store.ChatPassed(target: target(True, False), asker_muted: False),
      [line(1), own_flags, done],
    ),
    #(
      "an owner's leave",
      channels_rule_support.leave_request(10),
      store.ChatLeft(new_owner: Some(target(True, False))),
      [
        channels_rule_support.to(
          entry: channels_rule_support.own(1),
          delivery: Done(
            number: 1,
            outcome: channels_rule.Left(channel_id: 10, reason: 0),
          ),
        ),
        line(1),
      ],
    ),
  ]
  |> list.each(fn(row) {
    let #(case_name, asked, answer, expected) = row
    let state = channels_rule_support.world(characters: [1], memberships: [])
    let #(_, sent) =
      channels_rule_support.changed(
        state:,
        character: 1,
        request: asked,
        answer:,
      )
    assert #(case_name, sent) == #(case_name, expected)
  })
}

pub fn an_uncertain_kick_or_pass_brings_target_and_owner_up_to_date_test() -> Nil {
  use <- owned_test.run(10_000)
  // Character 1 asks, naming character 2 in another case than its own, and character 3 turns
  // out to own the channel.
  let named = fn(kind, name) {
    case kind {
      "kick" -> channel_rule.Kick(channel_type: 18, channel_id: 10, name:)
      _ -> channel_rule.PassOwner(channel_type: 18, channel_id: 10, name:)
    }
  }
  [
    #("kick", "kick", "abe CD", [1, 2]),
    #("pass", "pass", "ABE cd", [1, 2]),
    #("a target who is offline", "kick", "Nob Ody", [1]),
  ]
  |> list.each(fn(row) {
    let #(case_name, kind, name, owed) = row
    let state =
      channels_rule_support.world(characters: [1, 2, 3], memberships: [])
    let written =
      request(
        state:,
        ms: 100,
        character: 1,
        number: 1,
        request: named(kind, name),
      )
    let unknown =
      channels_rule_support.answered(
        state: written.state,
        ms: 200,
        ask: channels_rule_support.ask_id(written),
        outcome: step.NoAnswerInTime,
      )
    let assert store.SettleChatChannels(character_ids:, channel_ids:) =
      channels_rule_support.asked(unknown)
      as "a settle"
    assert #(
        case_name,
        list.sort(
          list.map(character_ids, store.character_id_number),
          int.compare,
        ),
        channel_ids,
      )
      == #(case_name, owed, [10])
    let done =
      channels_rule_support.answered(
        state: unknown.state,
        ms: 300,
        ask: channels_rule_support.ask_id(unknown),
        outcome: channels_rule_support.settled(
          epoch: 2,
          memberships: [],
          owners: [channels_rule_support.owner(channel: 10, character: 3)],
        ),
      )
    let sent = channels_rule_support.sends(done.effects)
    list.each(owed, fn(character) {
      assert #(
          case_name,
          list.contains(
            sent,
            channels_rule_support.to(
              entry: channels_rule_support.own(character),
              delivery: FullList([]),
            ),
          ),
        )
        == #(case_name, True)
    })
    assert #(
        case_name,
        list.contains(
          sent,
          channels_rule_support.to(
            entry: channels_rule_support.own(3),
            delivery: channels_rule.Flags(channel_id: 10, flags: 1),
          ),
        ),
      )
      == #(case_name, True)
  })
}
