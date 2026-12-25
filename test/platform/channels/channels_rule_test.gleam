//// The channels service's rule, one input at a time. Expected values come from these places.
//// - The client's ChatChannelResult numbers (`client-facts.toml` "opcode.0x1bb", `ChatLog.lua`
////   lines 140-148): 2 BadPassword, 12 AlreadyMember, 13 BadName, 18 InvalidPasswordText,
////   23 TooManyCustomChannels. A refused join is told in message 0x1bb with that number.
//// - The client's passed ownership: action 1 of message 0x1b5 (`client-facts.toml`
////   "opcode.0x1b5"), and the owner's flag 1 (`opcode.0x1b7`).
//// - The times of 5 s, to settle again and for a request to be too old, are guesses the server
////   makes.

import genesis_prime/character/chat/custom_channels
import genesis_prime/data/message/chat_channel_join_failed
import genesis_prime/data/message/chat_channel_left
import genesis_prime/data/message/chat_channel_result
import genesis_prime/platform/channels/channels_rule.{
  type State, Absent, Channel, Done, FullList, JoinRefused, NotRun, Request,
  ToEntry, ToMembers, Uncertain, Unhandled,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/channel_rule
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/channels_rule_support.{type Stepped}
import tools/owned_test

fn join(name: String) -> channel_rule.Request {
  channel_rule.Join(channel_type: 18, name:, password: "", number: 0)
}

fn leave(channel_id: Int) -> channel_rule.Request {
  channel_rule.Leave(channel_type: 18, channel_id:)
}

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
      request: join("Alpha"),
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
    #("join", join("Alpha"), step.NoAnswerInTime, []),
    #("leave", leave(10), step.EndedBeforeAnswer, [10]),
    #("stale", join("Alpha"), channels_rule_support.chat(store.ChatStale), []),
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
      request(state:, ms: 100, character: 1, number: 1, request: leave(10))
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
      command: Request(number: 1, request: join("Alpha"), sent_ms: 10_000 - age),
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
      #("request", Request(number: 1, request: join("Alpha"), sent_ms: 100)),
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
      command: Request(number: 1, request: join("Alpha"), sent_ms: 100),
    )
  let assert store.JoinChatChannel(..) = channels_rule_support.asked(present)
    as "the present entry is asked for"
  Nil
}

fn feature_holding(
  character character: Int,
  channel channel_id: Int,
) -> custom_channels.State {
  let player = feature_player(character)
  let #(state, _) =
    custom_channels.entered(state: custom_channels.new(), player:)
  let #(state, _) = custom_channels.terrain_ready(state:)
  custom_channels.delivered(
    state:,
    player:,
    addressed: ToEntry(
      entry: channels_rule_support.own(character),
      delivery: FullList([
        Channel(channel_id:, name: "One", number: 1, flags: 0),
      ]),
    ),
  ).0
}

fn feature_player(character: Int) -> custom_channels.Player {
  custom_channels.Player(
    connection: ConnectionId(character),
    character_id: store.character_id(character),
    name: channels_rule_support.name_of(character),
  )
}

fn frames(effects: List(custom_channels.Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      custom_channels.Send(frame) -> Ok(frame)
      custom_channels.Log(..) | custom_channels.Shell(..) -> Error(Nil)
    }
  })
}

pub fn a_leaver_drops_the_passed_ownership_notice_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = channels_rule_support.world(characters: [1, 2], memberships: [])
  let written =
    request(state:, ms: 100, character: 1, number: 1, request: leave(10))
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
  let player = feature_player(1)
  let #(leaver, _) =
    custom_channels.asked(
      state: feature_holding(character: 1, channel: 10),
      player:,
      request: leave(10),
      now_ms: 100,
    )
  let #(leaver, gone) =
    custom_channels.delivered(state: leaver, player:, addressed: left.1)
  let #(_, after) =
    custom_channels.delivered(state: leaver, player:, addressed: notice)
  let assert [leaving] = frames(gone) as "the left message"
  assert leaving.message_id == chat_channel_left.message_id
  assert frames(after) == []
  let #(_, staying) =
    custom_channels.delivered(
      state: feature_holding(character: 2, channel: 10),
      player: feature_player(2),
      addressed: notice,
    )
  let assert [action] = frames(staying) as "the notice"
  assert action.message_id == 0x01B5
}

pub fn each_refused_join_tells_its_result_test() -> Nil {
  use <- owned_test.run(10_000)
  let refused = fn(refusal) { Some(store.ChatRefused(refusal:)) }
  // The result the client is told, the join, and the store's answer to it, or none when the
  // store is not asked.
  [
    #(2, join("Alpha"), refused(store.WrongChatPassword)),
    #(12, join("Alpha"), refused(store.AlreadyChatMember)),
    #(13, join("two words"), None),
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
    #(23, join("Alpha"), refused(store.TooManyChatChannels)),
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
    let player = feature_player(1)
    let #(feature, _) =
      custom_channels.entered(state: custom_channels.new(), player:)
    let #(feature, _) =
      custom_channels.delivered(
        state: feature,
        player:,
        addressed: ToEntry(
          entry: channels_rule_support.own(1),
          delivery: FullList([]),
        ),
      )
    let #(feature, _) =
      custom_channels.asked(
        state: feature,
        player:,
        request: asked,
        now_ms: 100,
      )
    let #(_, effects) =
      custom_channels.delivered(state: feature, player:, addressed: delivery.1)
    let assert [sent] = frames(effects) as "one frame"
    let assert Ok(body) =
      chat_channel_join_failed.encode(
        chat_channel_join_failed.ChatChannelJoinFailed(
          channel_type: 18,
          name:,
          result: chat_channel_result.from_value(result),
        ),
      )
      as "the message encodes"
    assert #(result, sent.message_id, sent.body) == #(result, 0x01BB, body)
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
