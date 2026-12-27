//// The game connection and the custom channels: a request cut short, what reaches the client,
//// and what a map change, a refused transfer, a camp and the channel's process group do to what
//// is on its way. Expected values come from these places.
//// - The client's writers of 0x1ba (`0x1400866f0`), of 0x1be and 0x1d2 (`0x1400867f0`) and of
////   the five changes (`opcode.0x1bd`, `opcode.0x1cd`, `opcode.0x1ce`, `opcode.0x1cf`,
////   `opcode.0x1d0`): a body they do not make ends the connection.
//// - `client-facts.toml` "opcode.0x1bb" (a refused join), "opcode.0x1bc", "opcode.0x1bf" and
////   "opcode.0x1c8"; result 2 is BadPassword and 6 Throttled.
//// - `platform/socket/registry.gleam`: a line sent to a group is in each member's mailbox when
////   it is sent, so one sent before a member left is still taken after.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/chat_channel_join_request
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/chat_channel_leave_request
import genesis_prime/data/message/chat_channel_list_request
import genesis_prime/data/message/chat_line
import genesis_prime/map/message as map_message
import genesis_prime/platform/channels/channels_rule.{
  type Delivery, Absent, Channel, Done, Enter, FullList, Joined, Left, ToEntry,
}
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{ConnectionId, OwnEvent, WatchId, Woken}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import genesis_prime/unit/exchange as unit_exchange
import gleam/erlang/process
import gleam/list
import gleam/option.{None}
import gleam/otp/static_supervisor as supervisor
import root/ask_support
import support/channels_rule_support
import support/chat_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/message_support
import tools/open_wait
import tools/owned_test

/// The watch the character's channel feature opens on the channels service.
const channels_watch = WatchId(70)

const join_id = chat_channel_join_request.message_id

const channel_frames = [0x01B5, 0x01B7, 0x01BB, 0x01BC, 0x01BF, 0x01C0, 0x01D3]

pub fn a_channel_request_cut_short_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  [
    #("join", join_id, channels_rule_support.join_body("Alpha")),
    #(
      "leave",
      chat_channel_leave_request.message_id,
      channels_rule_support.channel_body(10),
    ),
    #(
      "list",
      chat_channel_list_request.message_id,
      channels_rule_support.channel_body(10),
    ),
    ..channels_rule_support.change_bodies(10)
  ]
  |> list.each(fn(row) {
    let #(name, message_id, whole) = row
    support.assert_short_bodies_end_the_connection(
      name:,
      bodies: support.short_bodies(whole),
      frame: fn(body) { support.keyed_world_message(message_id:, body:) },
    )
  })
}

fn entry(number: Int) -> channels_rule.Entry {
  channels_rule_support.entry(character: 42, on: 1, number:)
}

fn deliver(
  state: game_connection.State,
  number number: Int,
  delivery delivery: Delivery,
) {
  support.feed(
    state:,
    event: OwnEvent(
      Woken(
        unit_exchange.SentByChannels(ToEntry(entry: entry(number), delivery:)),
      ),
    ),
  )
}

/// A player in the world, its world loaded, holding `channels`.
fn holding(channels: List(channels_rule.Channel)) -> game_connection.State {
  let #(state, _) =
    support.read(
      state: support.in_world(),
      bytes: support.terrain_loaded_message(6009),
    )
  deliver(state, number: 1, delivery: FullList(channels:)).0
}

fn join(state: game_connection.State, name: String) {
  support.read(
    state:,
    bytes: support.keyed_world_message(
      message_id: join_id,
      body: channels_rule_support.join_body(name),
    ),
  )
}

fn leave(state: game_connection.State, channel_id: Int) {
  support.read(
    state:,
    bytes: support.keyed_world_message(
      message_id: chat_channel_leave_request.message_id,
      body: channels_rule_support.channel_body(channel_id),
    ),
  )
}

/// The custom channel messages the step writes: the join of a zone channel, which shares a
/// message with a custom one, is left out.
fn written(taken) -> List(Frame) {
  list.filter(support.written(taken), fn(frame) {
    list.contains(channel_frames, frame.message_id)
    && case chat_channel_joined.decode(frame.body) {
      Ok(joined) if frame.message_id == 0x01BC -> joined.channel_type == 18
      _ -> True
    }
  })
}

/// The channel groups the step joins and leaves.
fn groups(taken) -> List(#(String, Int)) {
  list.filter_map(rule_support.effects_of(taken), fn(effect) {
    case effect {
      step.OwnEffect(step.JoinGroup(address: step.CustomChannel(channel_id))) ->
        Ok(#("join", channel_id))
      step.OwnEffect(step.LeaveGroup(address: step.CustomChannel(channel_id))) ->
        Ok(#("leave", channel_id))
      _ -> Error(Nil)
    }
  })
}

fn channel(id: Int, name: String) -> channels_rule.Channel {
  Channel(channel_id: id, name:, number: 1, flags: 0)
}

fn joined_frame(id: Int, name: String) -> Frame {
  channels_rule_support.joined_frame(channel(id, name))
}

/// The group and channel messages of the step in the order the shell carries them out.
fn carried_order(taken) -> List(String) {
  list.filter_map(rule_support.effects_of(taken), fn(effect) {
    case effect {
      step.OwnEffect(step.JoinGroup(address: step.CustomChannel(_))) ->
        Ok("joins the group")
      step.OwnEffect(step.LeaveGroup(address: step.CustomChannel(_))) ->
        Ok("leaves the group")
      step.OwnEffect(step.Write(..)) -> Ok("writes")
      _ -> Error(Nil)
    }
  })
}

pub fn the_group_is_joined_before_the_client_reads_that_it_is_on_the_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  // Another player's line goes to whoever is in the group when it is sent, so a client that
  // reads its 0x01BC while its connection is not in the group misses a line said right then.
  let #(joining, _) = join(holding([]), "Alpha")
  let #(leaving, _) = leave(holding([channel(10, "Ten")]), 10)
  [
    #(
      "join result",
      deliver(
        joining,
        number: 1,
        delivery: Done(1, Joined(channel(5, "Alpha"))),
      ).1,
      [joined_frame(5, "Alpha")],
      ["joins the group", "writes"],
    ),
    #(
      "full list",
      deliver(
        holding([]),
        number: 1,
        delivery: FullList([channel(11, "Eleven")]),
      ).1,
      [joined_frame(11, "Eleven")],
      ["joins the group", "writes"],
    ),
    #(
      "leave result",
      deliver(leaving, number: 1, delivery: Done(1, Left(10, 0))).1,
      [channels_rule_support.left_frame(10)],
      ["leaves the group", "writes"],
    ),
  ]
  |> list.each(fn(row) {
    let #(case_name, taken, frames, order) = row
    assert #(case_name, written(taken)) == #(case_name, frames)
    assert #(case_name, carried_order(taken)) == #(case_name, order)
  })
}

pub fn a_refused_join_reaches_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, asked) = join(holding([]), "Alpha")
  assert rule_support.asked(asked) == None
  let #(_, refused) =
    deliver(
      state,
      number: 1,
      delivery: Done(1, channels_rule.JoinRefused(name: "Alpha", result: 2)),
    )
  assert written(refused) == [channels_rule_support.refused_frame("Alpha", 2)]
}

pub fn a_join_with_the_service_away_is_answered_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, lost) =
    support.feed(
      state: holding([]),
      event: step.WatchEnded(watch: channels_watch, end: step.Crashed),
    )
  assert list.contains(
    rule_support.effects_of(lost),
    support.channels_told(number: 2, command: Enter(name: "Ab Cd")),
  )
  // Nothing has come from the new watch: the join is refused at once, asking nothing, and the
  // next frame is taken.
  let #(state, first) = join(state, "Alpha")
  assert rule_support.asked(first) == None
  assert written(first) == [channels_rule_support.refused_frame("Alpha", 6)]
  let #(_, second) = join(state, "Beta")
  assert written(second) == [channels_rule_support.refused_frame("Beta", 6)]
}

pub fn a_change_with_the_service_away_is_answered_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) =
    support.feed(
      state: holding([channel(10, "Ten")]),
      event: step.WatchEnded(watch: channels_watch, end: step.Crashed),
    )
  // Nothing has come from the new watch: each change is refused at once with 6, Throttled,
  // asking nothing, and the next frame is taken.
  list.fold(channels_rule_support.change_bodies(10), state, fn(state, row) {
    let #(name, message_id, body) = row
    let #(state, taken) =
      support.read(
        state:,
        bytes: support.keyed_world_message(message_id:, body:),
      )
    assert #(name, rule_support.asked(taken)) == #(name, None)
    assert #(name, written(taken))
      == #(name, [channels_rule_support.result_frame(10, 6)])
    state
  })
  Nil
}

/// A dead character chooses the Holocrypt: the character leaves its map and joins the map it
/// goes to, which is a map change.
fn changed_map(state: game_connection.State) {
  let #(state, _) = support.killed(support.watched_by(state:, viewers: [2]))
  let #(state, chosen) = support.read(state:, bytes: support.holocrypt())
  let #(state, left) =
    support.answer(
      state:,
      taken: chosen,
      outcome: step.Answer(
        connection_exchange.FromGame(unit_exchange.FromMap(map_message.Left)),
      ),
    )
  support.map_joined(state, left)
}

/// What the step of a channel delivery, taken after the map change, does.
fn after_the_change(
  state: game_connection.State,
  arrival: fn(game_connection.State) ->
    #(game_connection.State, step.ConnectionStep(unit_exchange.Request)),
) {
  support.taken_after(answered: changed_map(state), arrived: [arrival])
}

pub fn channel_news_during_a_map_change_is_applied_after_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // A join out, a leave out, what the service's list adds, and the end of the service: each
  // arrives while the connection waits for the maps, and the shell gives it after their
  // answers.
  let #(joining, _) = join(holding([]), "Alpha")
  let #(leaving, _) = leave(holding([channel(10, "Ten")]), 10)
  [
    #(
      "join result",
      joining,
      fn(state) {
        deliver(
          state,
          number: 1,
          delivery: Done(1, Joined(channel(5, "Alpha"))),
        )
      },
      [joined_frame(5, "Alpha")],
      [#("join", 5)],
    ),
    #(
      "leave result",
      leaving,
      fn(state) { deliver(state, number: 1, delivery: Done(1, Left(10, 0))) },
      [channels_rule_support.left_frame(10)],
      [#("leave", 10)],
    ),
    #(
      "full list",
      holding([channel(10, "Ten")]),
      fn(state) {
        deliver(
          state,
          number: 1,
          delivery: FullList([channel(10, "Ten"), channel(11, "Eleven")]),
        )
      },
      [joined_frame(11, "Eleven")],
      [#("join", 11)],
    ),
  ]
  |> list.each(fn(row) {
    let #(case_name, state, arrival, frames, joined) = row
    let #(_, taken) = after_the_change(state, arrival)
    assert #(case_name, written(taken)) == #(case_name, frames)
    assert #(case_name, groups(taken)) == #(case_name, joined)
  })

  // The end of the service: the character enters the new one, and its list decides the join.
  let #(state, ended) =
    after_the_change(joining, fn(state) {
      support.feed(
        state:,
        event: step.WatchEnded(watch: channels_watch, end: step.Crashed),
      )
    })
  assert list.contains(
    rule_support.effects_of(ended),
    support.channels_told(number: 2, command: Enter(name: "Ab Cd")),
  )
  let #(_, listed) = deliver(state, number: 2, delivery: FullList([]))
  assert written(listed) == [channels_rule_support.refused_frame("Alpha", 6)]
}

pub fn a_refused_transfer_leaves_the_channel_groups_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = join(holding([channel(10, "Ten")]), "Alpha")
  let #(state, _) = support.killed(support.watched_by(state:, viewers: [2]))
  let #(state, chosen) = support.read(state:, bytes: support.holocrypt())
  let #(state, left) =
    support.answer(
      state:,
      taken: chosen,
      outcome: step.Answer(
        connection_exchange.FromGame(unit_exchange.FromMap(map_message.Left)),
      ),
    )
  let #(state, refused) =
    support.answer(
      state:,
      taken: left,
      outcome: step.Answer(
        connection_exchange.FromGame(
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
    support.channels_told(number: 1, command: Absent),
  )
  assert list.contains(effects, step.Unwatch(channels_watch))
  assert groups(refused) == [#("leave", 10)]
  let #(_, late) =
    deliver(state, number: 1, delivery: Done(1, Joined(channel(5, "Alpha"))))
  assert written(late) == []
  assert groups(late) == []
}

pub fn a_join_result_from_before_a_camp_is_not_shown_after_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = join(holding([]), "Alpha")
  let #(state, _) = support.camp_steps(state)
  let #(state, _) =
    support.entered_again_from(
      in_character_select: state,
      character: support.world_character(),
    )
  let #(state, loaded) =
    support.read(state:, bytes: support.terrain_loaded_message(6009))
  let alpha = channel(5, "Alpha")
  // The result of the join sent before the camp arrives, then the new entry's list.
  let #(state, old) =
    deliver(state, number: 1, delivery: Done(1, Joined(alpha)))
  let #(_, listed) = deliver(state, number: 2, delivery: FullList([alpha]))
  assert list.flat_map([loaded, old, listed], written)
    == [joined_frame(5, "Alpha")]
}

/// The registry's scope running under a supervisor of the test's own.
fn connections() -> registry.Registry(unit_exchange.Message) {
  let connections = registry.new()
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(connections))
    |> supervisor.start
    as "the registry started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  connections
}

/// The test process as the connection's shell: joins and leaves the groups the step asks.
fn carry_out_groups(
  connections connections: registry.Registry(unit_exchange.Message),
  groups groups: List(#(String, Int)),
) -> Nil {
  list.each(groups, fn(group) {
    let address = step.CustomChannel(group.1)
    case group.0 {
      "join" -> registry.join_group(registry: connections, address:)
      _ -> registry.leave_group(registry: connections, address:)
    }
  })
}

pub fn a_line_taken_after_a_leave_is_applied_is_dropped_test() -> Nil {
  use <- owned_test.run(60_000)
  let connections = connections()
  registry.join(registry: connections, connection: ConnectionId(1))
  carry_out_groups(connections:, groups: [#("join", 10)])
  let mailbox =
    registry.select_delivered(
      registry: connections,
      selector: process.new_selector(),
      mapping: fn(message) { message },
    )
  let taken_next = fn(state) {
    let message =
      open_wait.selected(selector: mailbox, what: "the next message")
    support.feed(state:, event: OwnEvent(Woken(message)))
  }
  let send = fn(delivery) {
    let assert Ok(_) =
      registry.deliver(
        connections,
        ConnectionId(1),
        unit_exchange.SentByChannels(ToEntry(entry: entry(1), delivery:)),
      )
      as "the connection is in the registry"
    Nil
  }
  let say = fn() {
    let line =
      chat_tell.Line(
        channel_type: chat_channel.Custom,
        channel_id: 10,
        text: message_support.basic_units("hi"),
        formats: [],
      )
    registry.deliver_group(
      connections,
      step.CustomChannel(10),
      unit_exchange.SentByChat(chat_tell.RealmLine(
        speaker: chat_support.other_player(),
        line:,
      )),
    )
  }
  let lines = fn(taken) {
    list.filter(support.written(taken), fn(frame) {
      frame.message_id == chat_line.message_id
    })
    |> list.length
  }

  let #(state, _) = leave(holding([channel(10, "Ten")]), 10)
  // The leave's result is queued before a line sent while the connection is still in the group.
  send(Done(1, Left(10, 0)))
  assert say() == Ok(Nil)
  let #(state, gone) = taken_next(state)
  assert written(gone) == [channels_rule_support.left_frame(10)]
  carry_out_groups(connections:, groups: groups(gone))
  let #(state, late) = taken_next(state)
  assert lines(late) == 0
  // Out of the group, the next line does not reach the connection.
  assert say() == Error(Nil)

  // Joined again, a new line is written.
  let #(state, _) = join(state, "Ten")
  send(Done(2, Joined(channel(10, "Ten"))))
  let #(state, back) = taken_next(state)
  carry_out_groups(connections:, groups: groups(back))
  assert say() == Ok(Nil)
  let #(_, heard) = taken_next(state)
  assert lines(heard) == 1
}
