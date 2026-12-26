//// The running channels service over a real store: a store that does not answer, its end
//// between a commit and what it tells, its restart under its supervisor (`server.channels`) and
//// its supervisor's end. A connection is stood in for by a process in the connection registry
//// that passes on what the service sends it, and by the character's channel feature
//// (`character/chat/custom_channels`), stepped by the test.

import genesis_prime/character/chat/custom_channels.{type Effect, type State}
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/channels/channels_rule.{
  type Addressed, Done, FullList, ToEntry, Uncertain,
}
import genesis_prime/platform/channels/channels_service
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/platform/store/worker
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/dict
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/list
import gleam/otp/static_supervisor as supervisor
import platform/store/account_store_support
import root/ask_support
import support/chat_store_support.{type Cast}
import support/driven_time
import support/login_support
import support/mailbox_support
import support/number_support
import support/stand_in_support
import support/supervisor_children
import tools/open_wait
import tools/owned_test

/// Starts a stand-in connection of this number, which passes on what the service sends it.
fn connect(
  settings settings: server.Settings,
  number number: Int,
  deliveries deliveries: Subject(#(Int, Addressed)),
) -> Nil {
  let _connection =
    stand_in_support.connect(
      registry: settings.registry,
      number:,
      deliveries:,
      kept: fn(message) {
        case message {
          exchange.SentByChannels(addressed:) -> Ok(addressed)
          _ -> Error(Nil)
        }
      },
    )
  Nil
}

fn next(deliveries: Subject(#(Int, Addressed))) -> #(Int, Addressed) {
  open_wait.received(from: deliveries, what: "a delivery of the service")
}

/// Tells the running service what the effects ask of it.
fn told(
  settings settings: server.Settings,
  effects effects: List(Effect),
) -> Nil {
  list.each(effects, fn(effect) {
    case effect {
      custom_channels.Shell(custom_channels.TellChannels(message:, ..)) -> {
        let assert Ok(_) =
          service.send_by_name(
            name: settings.channels,
            message: TellCall(message:),
          )
          as "the channels service is running"
        Nil
      }
      _ -> Nil
    }
  })
}

/// The character `id`, standing for connection `number`.
fn player(number number: Int, id id: Int) -> custom_channels.Player {
  custom_channels.Player(
    connection: ConnectionId(number),
    character_id: store.character_id(id),
    name: "Member " <> int.to_string(number),
  )
}

/// The feature of a character that entered the world, having told the service.
fn entered(
  settings settings: server.Settings,
  player player: custom_channels.Player,
) -> State {
  let #(state, effects) =
    custom_channels.entered(state: custom_channels.new(), player:)
  told(settings:, effects:)
  state
}

/// One settle answers the entries already in the service's mailbox.
fn settle_now(
  settings settings: server.Settings,
  time time: driven_time.Time,
) -> Nil {
  let assert Ok(pid) = process.named(settings.channels)
  mailbox_support.settled(pid)
  driven_time.advance(time, ms: 1)
}

/// The feature after it took what its connection was sent.
fn take(
  state state: State,
  player player: custom_channels.Player,
  addressed addressed: Addressed,
) -> State {
  custom_channels.delivered(state:, player:, addressed:).0
}

/// The channels the feature holds as `#(channel id, name, number, flags)`, by channel id.
fn held(state: State) -> List(#(Int, String, Int, Int)) {
  state.held
  |> list.map(fn(channel) {
    #(channel.channel_id, channel.name, channel.number, channel.flags)
  })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// The same of the places Postgres holds for the character.
fn stored(
  cast cast: Cast,
  character id: Int,
) -> List(#(Int, String, Int, Int)) {
  let assert store.ChatMemberships(memberships:) =
    chat_store_support.load(store: cast.store, characters: [id])
    as "the places are loaded"
  memberships
  |> list.map(fn(one) {
    #(
      one.channel_id,
      one.name,
      one.number,
      channel_rule.flag_word(
        owner: one.is_owner,
        moderator: one.is_moderator,
        muted: one.is_muted,
      ),
    )
  })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// The server's settings over the store of the cast, with the driven clock and, for the
/// channels service, the waits `limits`.
fn settings_for(
  cast cast: Cast,
  time time: driven_time.Time,
  ask_ms ask_ms: Int,
) -> server.Settings {
  let settings = login_support.servers_settings_on(time:)
  server.Settings(
    ..settings,
    store: cast.store.name,
    channels_limits: channels_rule.Settings(
      ..settings.channels_limits,
      ask_ms:,
      request_ms: ask_support.beyond_the_test_ms,
    ),
  )
}

/// The channels service alone under a supervisor with the registry, as `server.channels` starts
/// it, with `directory` to carry its store asks.
fn start_service(
  settings settings: server.Settings,
  directory directory: fn(store.Request, Deadline, fn(store.Answer) -> Nil) ->
    Result(service.Sent, Nil),
) -> Nil {
  let reach =
    service.Reach(
      ..service.watch_only(locate: server.locate(settings)),
      send: fn(to, addressed) {
        case to {
          step.Connection(connection:) ->
            registry.deliver(
              settings.registry,
              connection,
              exchange.SentByChannels(addressed:),
            )
          _ -> Error(Nil)
        }
      },
    )
  let service =
    service_shell.supervised(
      name: settings.channels,
      settings: channels_service.settings(
        limits: settings.channels_limits,
        reach:,
        directory:,
        shutdown_ms: settings.channels_shutdown_ms,
        time: settings.service_time,
      ),
    )
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(service)
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
}

/// What the test makes of one of the service's store asks.
type Way {
  /// The store is asked.
  Forward
  /// A worker that never answers is all the service gets.
  Silent
}

/// A process that answers each call of `next_way` with the next of `ways`, and with `Forward`
/// once they are spent. The service's directory runs in the service, which the test's clock
/// waits for, so the test says beforehand what each ask gets.
fn ways_in_turn(ways ways: List(Way)) -> Subject(Subject(Way)) {
  let made = process.new_subject()
  let _dispenser =
    process.spawn(fn() {
      let asked = process.new_subject()
      process.send(made, asked)
      dispense(asked:, ways:)
    })
  open_wait.received(from: made, what: "the dispenser's subject")
}

fn dispense(asked asked: Subject(Subject(Way)), ways ways: List(Way)) -> Nil {
  let reply = process.receive_forever(asked)
  case ways {
    [way, ..rest] -> {
      process.send(reply, way)
      dispense(asked:, ways: rest)
    }
    [] -> {
      process.send(reply, Forward)
      dispense(asked:, ways: [])
    }
  }
}

fn next_way(dispenser: Subject(Subject(Way))) -> Way {
  let reply = process.new_subject()
  process.send(dispenser, reply)
  process.receive_forever(reply)
}

pub fn a_store_deadline_does_not_end_the_channels_service_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 2, characters: 1)
  let time = driven_time.new()
  // The wait for the store counts on the node's clock: long enough for the real store's answer.
  let settings = settings_for(cast:, time:, ask_ms: 3000)
  // The settle of the entry, then the join, which is not answered.
  let ways = ways_in_turn([Forward, Silent])
  start_service(settings:, directory: fn(request, due, reply) {
    case next_way(ways) {
      Forward -> worker.ask(cast.store.name, request, due, reply)
      Silent ->
        Ok(service.ToWorker(process.spawn_unlinked(process.sleep_forever)))
    }
  })
  let assert Ok(pid) = process.named(settings.channels)
  let deliveries = process.new_subject()
  connect(settings:, number: 1, deliveries:)
  let player = player(number: 1, id: chat_store_support.first(cast:))
  let state = entered(settings:, player:)
  settle_now(settings:, time:)
  let state = take(state:, player:, addressed: next(deliveries).1)
  let join = fn(state, name) {
    let #(state, effects) =
      custom_channels.asked(
        state:,
        player:,
        request: channel_rule.Join(
          channel_type: 18,
          name:,
          password: "",
          number: 0,
        ),
        now_ms: driven_time.now(time:).monotonic_ms,
      )
    told(settings:, effects:)
    state
  }

  // The join's ask is not answered: at its deadline the service settles, and the asker gets its
  // list and the end of its request.
  let state = join(state, "Alpha")
  let listed = next(deliveries).1
  let assert ToEntry(delivery: FullList(channels: []), ..) = listed
    as "nothing was joined"
  let ended = next(deliveries).1
  let assert ToEntry(delivery: Done(number: 1, outcome: Uncertain), ..) = ended
    as "the request's end"
  let state = take(state:, player:, addressed: listed)
  let state = take(state:, player:, addressed: ended)

  // The same service takes the next join.
  let state = join(state, "Beta")
  let state = take(state:, player:, addressed: next(deliveries).1)
  assert process.named(settings.channels) == Ok(pid)
  assert list.map(held(state), fn(channel) { channel.1 }) == ["Beta"]
  assert held(state)
    == stored(cast:, character: chat_store_support.first(cast:))
  account_store_support.stop(cast.store)
}

/// Ends the service and returns its successor, once it has taken a message, so that it has read
/// the clock the test moves.
fn restarted(settings settings: server.Settings) -> process.Pid {
  let assert Ok(old) = process.named(settings.channels)
  process.kill(old)
  let new = ask_support.await_new_pid(name: settings.channels, not: old)
  mailbox_support.settled(new)
  new
}

/// The feature's watch ended with the service, and it enters again.
fn entered_again(
  settings settings: server.Settings,
  state state: State,
  player player: custom_channels.Player,
) -> State {
  let assert Ok(#(state, effects)) =
    custom_channels.watch_ended(
      state:,
      player:,
      watch: custom_channels.service_watch,
      end: step.Crashed,
    )
    as "the watch is the feature's"
  told(settings:, effects:)
  state
}

pub fn a_change_committed_before_the_service_died_is_seen_after_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // What the owner asks, and the places each of the two holds after the restart, as the
  // channel's flag word.
  [
    #(
      "leave",
      fn(channel) {
        channel_rule.Leave(channel_type: 18, channel_id: channel)
      },
      [],
      [1],
    ),
    #(
      "kick",
      fn(channel) {
        channel_rule.Kick(channel_type: 18, channel_id: channel, name: "abe cd")
      },
      [1],
      [],
    ),
  ]
  |> list.each(fn(row) {
    let #(case_name, asked, owner_holds, other_holds) = row
    committed_before_the_service_died(
      case_name:,
      asked:,
      owner_holds:,
      other_holds:,
    )
  })
}

/// The first of two members of a channel, its owner, asks a change that the store commits and
/// whose answer never reaches the service, which then dies; each holds what Postgres holds
/// once both have entered the next service.
fn committed_before_the_service_died(
  case_name case_name: String,
  asked asked: fn(Int) -> channel_rule.Request,
  owner_holds owner_holds: List(Int),
  other_holds other_holds: List(Int),
) -> Nil {
  let cast = chat_store_support.cast(pool_size: 2, characters: 2)
  let owner = chat_store_support.nth(cast:, index: 0)
  let other = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store: cast.store, name: "Alpha", members: [
      owner,
      other,
    ])
  let time = driven_time.new()
  let settings =
    settings_for(cast:, time:, ask_ms: ask_support.beyond_the_test_ms)
  let committed = process.new_subject()
  start_service(settings:, directory: fn(request, due, reply) {
    let reply = case request {
      // The store commits the change, and its answer never reaches the service.
      store.Chat(store.LeaveChatChannel(..))
      | store.Chat(store.KickChatMember(..)) -> fn(_answer) {
        process.send(committed, Nil)
      }
      _ -> reply
    }
    worker.ask(cast.store.name, request, due, reply)
  })
  let deliveries = process.new_subject()
  connect(settings:, number: 1, deliveries:)
  connect(settings:, number: 2, deliveries:)
  let first = player(number: 1, id: owner)
  let second = player(number: 2, id: other)
  let one = entered(settings:, player: first)
  let two = entered(settings:, player: second)
  settle_now(settings:, time:)
  let apply = fn(one, two, count) {
    list.fold(
      number_support.counting(from: 1, count:),
      #(one, two),
      fn(states, _) {
        case next(deliveries) {
          #(1, addressed) -> #(
            take(state: states.0, player: first, addressed:),
            states.1,
          )
          #(_, addressed) -> #(
            states.0,
            take(state: states.1, player: second, addressed:),
          )
        }
      },
    )
  }
  let #(one, two) = apply(one, two, 2)
  let #(one, effects) =
    custom_channels.asked(
      state: one,
      player: first,
      request: asked(channel),
      now_ms: driven_time.now(time:).monotonic_ms,
    )
  told(settings:, effects:)
  open_wait.received(from: committed, what: "the change to have committed")

  let _new = restarted(settings:)
  let one = entered_again(settings:, state: one, player: first)
  let two = entered_again(settings:, state: two, player: second)
  settle_now(settings:, time:)
  let #(one, two) = apply(one, two, 2)
  let words = fn(state) { list.map(held(state), fn(held) { held.3 }) }
  assert #(case_name, words(one), words(two))
    == #(case_name, owner_holds, other_holds)
  account_store_support.stop(cast.store)
}

pub fn a_restarted_channels_service_gives_each_of_100_what_postgres_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 2, characters: 0)
  let count = 100
  chat_store_support.insert_pads(
    store: cast.store,
    account: cast.account,
    count:,
  )
  // Ten channels of ten members, and every tenth character in an eleventh under number 7.
  chat_store_support.run(
    store: cast.store,
    sql: "insert into \"character\".character_chat_channel (name) select 'Room ' || n from generate_series(0, 10) as n",
  )
  chat_store_support.run(
    store: cast.store,
    sql: "insert into \"character\".character_chat_member (channel_id, character_id, is_owner, slot) select channel.channel_id, character.character_id, row_number() over (partition by channel.channel_id order by character.character_id) = 1, case when channel.name = 'Room 10' then 7 else 1 end from character join \"character\".character_chat_channel as channel on channel.name = 'Room ' || ("
      <> chat_store_support.pad_number_sql
      <> " % 10) or (channel.name = 'Room 10' and "
      <> chat_store_support.pad_number_sql
      <> " % 10 = 0)",
  )
  let ids =
    list.map(chat_store_support.rows(store: cast.store), fn(row) {
      row.character_id
    })
    |> list.unique
    |> list.sort(int.compare)
  assert list.length(ids) == count

  let time = driven_time.new()
  let settings =
    settings_for(cast:, time:, ask_ms: ask_support.beyond_the_test_ms)
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(server.channels(settings))
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  let deliveries = process.new_subject()
  let players =
    list.index_map(ids, fn(id, index) {
      connect(settings:, number: index + 1, deliveries:)
      player(number: index + 1, id:)
    })
  // Every entry is in the mailbox before the clock moves, so one settle answers them; then each
  // connection is sent its list.
  let settled = fn(states: List(#(custom_channels.Player, State))) {
    settle_now(settings:, time:)
    let lists =
      list.fold(states, dict.new(), fn(lists, _) {
        let #(number, addressed) = next(deliveries)
        assert !dict.has_key(lists, number) as "one delivery each"
        dict.insert(lists, number, addressed)
      })
    list.map(states, fn(one) {
      let #(player, state) = one
      let ConnectionId(number) = player.connection
      let assert Ok(addressed) = dict.get(lists, number) as "its list"
      #(player, take(state:, player:, addressed:))
    })
  }
  let states =
    list.map(players, fn(player) { #(player, entered(settings:, player:)) })
    |> settled
  let _new = restarted(settings:)
  let states =
    list.map(states, fn(one) {
      #(one.0, entered_again(settings:, state: one.1, player: one.0))
    })
    |> settled
  list.each(states, fn(one) {
    let #(player, state) = one
    let id = store.character_id_number(player.character_id)
    assert #(id, held(state)) == #(id, stored(cast:, character: id))
    assert held(state) != []
  })
  account_store_support.stop(cast.store)
}

pub fn the_server_goes_on_when_the_channels_supervisor_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let settings = login_support.servers_settings_on(time:)
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(server.channels(settings))
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  let assert [registry_pid, channels] =
    supervisor_children.in_start_order(tree.pid)
    as "the registry and the channels supervisor"
  let ended = process.monitor(channels)
  // Three restarts in a minute are allowed, and the fourth end of the service ends its
  // supervisor.
  list.each([1, 2, 3], fn(_) {
    let _new = restarted(settings:)
    Nil
  })
  let assert Ok(last) = process.named(settings.channels)
  process.kill(last)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(ended, fn(down) { down })
    |> process.selector_receive_forever
  assert supervisor_children.in_start_order(tree.pid) == [registry_pid]
  assert process.is_alive(tree.pid)
  assert process.named(settings.channels) == Error(Nil)
}
