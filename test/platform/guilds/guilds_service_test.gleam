//// The running guilds service over a real store: its restart under its supervisor
//// (`server.guilds`), and a change whose reply or whose asker is lost. A connection is stood in
//// for by a process in the connection registry that passes on what the service sends it, and
//// after a restart by the character's guild feature (`character/guild/guild`), stepped by the
//// test.

import genesis_prime/character/character_ask
import genesis_prime/character/guild/guild.{
  type Effect, type Player, type State, JoinChannel, LeaveChannel, Player, Send,
  Shell, TellGuilds,
}
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_member_change
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_removed
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_result_notice
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/guilds/guilds_rule.{
  type Addressed, Change, ChangeRequest, Done, Enter, FromCharacter, Notice,
  Standing, Unsettled,
}
import genesis_prime/platform/guilds/guilds_service
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{type CharacterId, GuildId}
import genesis_prime/platform/store/worker
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/string
import platform/store/account_store_support.{type Store}
import platform/store/guild_store_support
import pog
import root/ask_support
import support/already_there
import support/character_tables
import support/driven_time
import support/facts_support
import support/guilds_rule_support
import support/item_builder
import support/login_support
import support/mailbox_support
import tools/open_wait
import tools/owned_test

const realm = 1

const now_unix_ms = 1_700_000_000_000

/// A wait of the service's that no passing test reaches.
const beyond_the_test_ms = 600_000

/// A guild of two members, the first its leader: the leader as it is logged in, the other
/// member's character and the guild's id.
fn a_guild_of_two(
  store store: Store,
) -> #(guild_store_support.Founder, CharacterId, Int) {
  let #(account, first, second) =
    account_store_support.two_characters(store:, class_id: 4)
  let leader = guild_store_support.founder(store:, account:, number: first)
  let guild =
    guild_store_support.founded(store:, founder: leader, name: "Iron Oak")
  guild_store_support.joins(store:, number: second, guild:)
  let GuildId(number) = guild
  #(leader, store.character_id(second), number)
}

/// Starts a stand-in connection of this number, which passes on what the service sends it.
fn connect(
  settings settings: server.Settings,
  number number: Int,
  deliveries deliveries: Subject(#(Int, Addressed)),
) -> process.Pid {
  let ready = process.new_subject()
  let registry = settings.registry
  let connection =
    process.spawn_unlinked(fn() {
      registry.join(registry:, connection: ConnectionId(number))
      process.send(ready, Nil)
      pass_on(registry:, number:, deliveries:)
    })
  open_wait.received(
    from: ready,
    what: "the stand-in connection to join the registry",
  )
  connection
}

fn pass_on(
  registry registry: registry.Registry(exchange.Message),
  number number: Int,
  deliveries deliveries: Subject(#(Int, Addressed)),
) -> Nil {
  let selector =
    registry.select_delivered(
      registry:,
      selector: process.new_selector(),
      mapping: fn(message) { message },
    )
  case process.selector_receive_forever(selector) {
    exchange.SentByGuilds(addressed:) ->
      process.send(deliveries, #(number, addressed))
    _ -> Nil
  }
  pass_on(registry:, number:, deliveries:)
}

/// Tells the service what the effects ask of it.
fn told(
  settings settings: server.Settings,
  effects effects: List(Effect),
) -> Nil {
  list.each(effects, fn(effect) {
    case effect {
      Shell(TellGuilds(message:, ..)) -> {
        let assert Ok(_) =
          service.send_by_name(
            name: settings.guilds,
            message: TellCall(message:),
          )
          as "the guilds service is running"
        Nil
      }
      _ -> Nil
    }
  })
}

fn next(deliveries: Subject(#(Int, Addressed)), to number: Int) -> Addressed {
  let #(on, addressed) =
    open_wait.received(from: deliveries, what: "a delivery of the service")
  assert on == number as string.inspect(addressed)
  addressed
}

fn delivered(
  state: State,
  player: Player,
  addressed: Addressed,
) -> #(State, List(Effect)) {
  guild.delivered(state:, player:, addressed:, now_unix_ms:)
}

fn frame_ids(effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Send(frame:) -> Ok(frame.message_id)
      _ -> Error(Nil)
    }
  })
}

fn channels(effects: List(Effect)) -> List(guild.ShellEffect) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Shell(JoinChannel(..) as change) | Shell(LeaveChannel(..) as change) ->
        Ok(change)
      _ -> Error(Nil)
    }
  })
}

/// Takes the next two deliveries, one to each of the connections 1 and 2, in whichever order
/// they come.
fn one_each(deliveries: Subject(#(Int, Addressed))) -> #(Addressed, Addressed) {
  let taken =
    list.map([1, 2], fn(_) {
      open_wait.received(from: deliveries, what: "a delivery to each member")
    })
  let assert [#(1, first), #(2, second)] =
    list.sort(taken, fn(a, b) { int.compare(a.0, b.0) })
    as "one for each"
  #(first, second)
}

/// A running guilds service, its two members in the world and settled: the leader on
/// connection 1, the other on connection 2.
type Running {
  Running(
    store: Store,
    settings: server.Settings,
    deliveries: Subject(#(Int, Addressed)),
    leaders_connection: process.Pid,
    guild_id: Int,
    leader: guild_store_support.Founder,
    time: driven_time.Time,
    /// The leader asks to disband the guild.
    disband: fn() -> Nil,
  )
}

/// Starts the service with `answered` between the store and the service's change: it is given
/// the store's answer of a committed change and what takes the answer to the service.
fn running(
  answered answered: fn(store.Answer, fn(store.Answer) -> Nil) -> Nil,
) -> Running {
  let store = account_store_support.start_store(pool_size: 2)
  let #(leader, member, guild_id) = a_guild_of_two(store:)
  let time = driven_time.new()
  let settings = login_support.servers_settings_on(time:)
  let reach =
    service.Reach(
      ..service.watch_only(locate: server.locate(settings)),
      send: fn(to, addressed) {
        case to {
          step.Connection(connection:) ->
            registry.deliver(
              settings.registry,
              connection,
              exchange.SentByGuilds(addressed:),
            )
          _ -> Error(Nil)
        }
      },
    )
  let directory = fn(request, due, reply) {
    let reply = case request {
      store.Guilds(store.ChangeGuild(..)) -> answered(_, reply)
      _ -> reply
    }
    worker.ask(store.name, request, due, reply)
  }
  let service =
    service_shell.supervised(
      name: settings.guilds,
      settings: guilds_service.settings(
        limits: guilds_rule.Settings(
          ..settings.guilds_limits,
          ask_ms: beyond_the_test_ms,
          request_ms: beyond_the_test_ms,
        ),
        reach:,
        directory:,
        shutdown_ms: settings.guilds_shutdown_ms,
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
  let deliveries = process.new_subject()
  let leaders_connection = connect(settings:, number: 1, deliveries:)
  let _second = connect(settings:, number: 2, deliveries:)
  list.each([#(1, leader.character), #(2, member)], fn(row) {
    tell_service(
      settings:,
      message: FromCharacter(
        connection: ConnectionId(row.0),
        character: row.1,
        command: Enter(level: 12, arrived: True, enter_number: 1),
      ),
    )
  })
  // Both entries are in the mailbox before the clock moves, so one settle answers them.
  let assert Ok(pid) = process.named(settings.guilds)
  mailbox_support.settled(pid)
  driven_time.advance(time, ms: 1)
  let _standings = one_each(deliveries)
  let disband = fn() {
    tell_service(
      settings:,
      message: FromCharacter(
        connection: ConnectionId(1),
        character: leader.character,
        command: Change(
          change: store.Disband(guild: GuildId(guild_id)),
          guild_name: "Iron Oak",
          account_id: leader.account,
          session_epoch: leader.epoch,
          sent_ms: driven_time.now(time:).monotonic_ms,
        ),
      ),
    )
  }
  Running(
    store:,
    settings:,
    deliveries:,
    leaders_connection:,
    guild_id:,
    leader:,
    time:,
    disband:,
  )
}

fn tell_service(
  settings settings: server.Settings,
  message message: guilds_rule.Message,
) -> Nil {
  let assert Ok(_) =
    service.send_by_name(name: settings.guilds, message: TellCall(message:))
    as "the guilds service is running"
  Nil
}

fn guilds_held(store: Store) -> Int {
  guild_store_support.count(store:, query: "select count(*)::bigint from guild")
}

pub fn guild_service_settles_after_a_reply_lost_following_the_commit_test() -> Nil {
  use <- owned_test.run(60_000)
  // The store commits and its answer never reaches the service.
  let running = running(fn(_answer, _to_service) { Nil })
  running.disband()
  let taken =
    list.repeat(Nil, 5)
    |> list.map(fn(_) {
      open_wait.received(from: running.deliveries, what: "the doubt's news")
    })
  let of_connection = fn(number) {
    list.filter_map(taken, fn(row) {
      case row.0 == number {
        True -> Ok({ row.1 }.delivery)
        False -> Error(Nil)
      }
    })
  }
  let none = Standing(guild: None, online_count: 0, enter_number: 1)
  assert of_connection(1)
    == [
      Unsettled,
      none,
      Done(
        ends: ChangeRequest,
        guild: GuildId(running.guild_id),
        name: "Iron Oak",
        result: None,
        rank_index: 0,
      ),
    ]
  assert of_connection(2) == [Unsettled, none]
  assert guilds_held(running.store) == 0
}

pub fn guild_service_finishes_a_change_whose_asker_died_test() -> Nil {
  use <- owned_test.run(60_000)
  // The store's answer is held until the leader's connection has ended.
  let held = process.new_subject()
  let running =
    running(fn(answer, to_service) {
      let release = process.new_subject()
      process.send(held, release)
      let Nil = process.receive_forever(release)
      to_service(answer)
    })
  running.disband()
  let release =
    open_wait.received(from: held, what: "the change to have committed")
  let ended = process.monitor(running.leaders_connection)
  process.kill(running.leaders_connection)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(ended, fn(down) { down })
    |> process.selector_receive_forever
  process.send(release, Nil)

  assert next(running.deliveries, to: 2).delivery
    == Notice(
      guild: GuildId(running.guild_id),
      result: guild_result.GuildDisbanded,
      name: "Iron Oak",
      rank_index: 0,
    )
  assert next(running.deliveries, to: 2).delivery
    == Standing(guild: None, online_count: 0, enter_number: 1)
  assert guilds_held(running.store) == 0
}

pub fn guild_service_restart_gets_its_members_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(leader, member, guild_id) = a_guild_of_two(store:)
  let leader = leader.character
  // The service's clock is the test's: the settle's timer of 0 ms fires when the test moves it.
  let time = driven_time.new()
  let settings = login_support.servers_settings_on(time:)
  // The store's answer and a roster request are waited for past the test's end.
  let settings =
    server.Settings(
      ..settings,
      store: store.name,
      guilds_limits: guilds_rule.Settings(
        ..settings.guilds_limits,
        ask_ms: beyond_the_test_ms,
        request_ms: beyond_the_test_ms,
      ),
    )
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(server.guilds(settings))
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  let deliveries = process.new_subject()
  let _first_pid = connect(settings:, number: 1, deliveries:)
  let _second_pid = connect(settings:, number: 2, deliveries:)
  let of = fn(number, character) {
    Player(
      connection: ConnectionId(number),
      character_id: character,
      name: "Member",
      account_id: store.AccountId(number),
      session_epoch: guilds_rule_support.session_epoch(),
      level: 12,
      path: 0,
      tables: character_tables.shared(),
    )
  }
  let first = of(1, leader)
  let second = of(2, member)
  let enter = fn(state, player) {
    let #(state, effects) = guild.entered(state:, player:, realm_id: realm)
    told(settings:, effects:)
    driven_time.advance(time, ms: 1)
    state
  }

  let one = enter(guild.new(), first)
  let #(one, effects) = delivered(one, first, next(deliveries, to: 1))
  assert channels(effects) == [JoinChannel(GuildId(guild_id))]
  assert frame_ids(effects) == [guild_list.message_id]

  // The other member comes into the world: it gets its view, and the leader hears of it.
  let two = enter(guild.new(), second)
  let taken =
    list.repeat(Nil, 3)
    |> list.map(fn(_) {
      open_wait.received(from: deliveries, what: "the second entry's news")
    })
  let of_connection = fn(number) {
    list.filter_map(taken, fn(row) {
      case row.0 == number {
        True -> Ok(row.1)
        False -> Error(Nil)
      }
    })
  }
  let assert [standing] = of_connection(2)
  let #(two, effects) = delivered(two, second, standing)
  assert channels(effects) == [JoinChannel(GuildId(guild_id))]
  assert frame_ids(effects) == [guild_list.message_id]
  let assert Some(shown) = two.guild
  assert shown.member.rank_index == 9
  let #(one, heard) =
    list.fold(of_connection(1), #(one, []), fn(so_far, addressed) {
      let #(state, effects) = delivered(so_far.0, first, addressed)
      #(state, list.append(so_far.1, frame_ids(effects)))
    })
  assert heard
    == [guild_member_change.message_id, guild_result_notice.message_id]

  let assert Ok(old) = process.named(settings.guilds)
  process.kill(old)
  let new = ask_support.await_new_pid(name: settings.guilds, not: old)
  // The new service has read the clock once it takes a message, so the advance finds it.
  mailbox_support.settled(new)
  // Each connection's watch ends with the service, and it enters again.
  let again = fn(state, player) {
    let assert Ok(#(state, effects)) =
      guild.watch_ended(
        state:,
        player:,
        watch: guild.service_watch,
        end: step.Crashed,
      )
    told(settings:, effects:)
    state
  }
  let one = again(one, first)
  let two = again(two, second)
  // Both entries are in the mailbox before the clock moves, so one settle answers them.
  mailbox_support.settled(new)
  driven_time.advance(time, ms: 1)

  let #(to_one, to_two) = one_each(deliveries)
  let #(one, effects) = delivered(one, first, to_one)
  assert channels(effects) == [] as "the channel is kept"
  assert frame_ids(effects)
    == [guild_removed.message_id, guild_joined.message_id]
  let assert Some(shown) = one.guild
  assert shown.member_count == 2 && shown.member.rank_index == 0
  let #(two, effects) = delivered(two, second, to_two)
  assert frame_ids(effects)
    == [guild_removed.message_id, guild_joined.message_id]

  // Nothing else was sent: the next delivery to each answers what it asks now.
  list.each([#(1, one, first), #(2, two, second)], fn(row) {
    let #(number, state, player) = row
    let #(_, effects) =
      guild.operated(
        state:,
        player:,
        request: GuildOperationRequest(
          realm_id: realm,
          guild_id:,
          rank: 0,
          name: "",
          data: 0,
          operation: guild_operation.RequestRoster,
        ),
        realm_id: realm,
        now_ms: 0,
      )
    told(settings:, effects:)
    let assert guilds_rule.RosterPart(..) =
      next(deliveries, to: number).delivery
      as "no member is said to have come online"
    let assert guilds_rule.Done(result: None, ..) =
      next(deliveries, to: number).delivery
  })
}

pub fn guild_service_answers_no_one_twice_after_its_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  // The store commits the move and the service is killed before it reads the answer.
  let held = process.new_subject()
  let running =
    running(fn(answer, to_service) {
      let release = process.new_subject()
      process.send(held, release)
      let Nil = process.receive_forever(release)
      to_service(answer)
    })
  let Running(store:, settings:, leader:, guild_id:, time:, ..) = running
  let credits = guild_store_support.held_credits(store:, number: leader.number)
  let replies = process.new_subject()
  let assert Ok(service.ToService(pid:)) =
    service.call(
      name: settings.guilds,
      message: FromCharacter(
        connection: ConnectionId(1),
        character: leader.character,
        command: guilds_rule.BankMoney(
          guild: GuildId(guild_id),
          amount: -100,
          held: credits,
          cap: 0x7FFFFFFFFFFFFFFF,
          account_id: leader.account,
          session_epoch: leader.epoch,
          answer_by_ms: driven_time.now(time:).monotonic_ms + beyond_the_test_ms,
        ),
      ),
      reply: process.send(replies, _),
    )
    as "the guilds service is running"
  let release =
    open_wait.received(from: held, what: "the move to have committed")
  let ended = process.monitor(pid)
  process.kill(pid)
  let _reason =
    ask_support.ended(watched: ended, what: "the killed service to end")
  let new = ask_support.await_new_pid(name: settings.guilds, not: pid)
  process.send(release, Nil)
  mailbox_support.settled(new)

  // The asker's call ends with no answer, on which its connection ends.
  let assert character_ask.Lost(..) =
    character_ask.next(
      kind: character_ask.BankingGuild(
        guild: GuildId(guild_id),
        seq: 1,
        facts: facts_support.none(),
      ),
      outcome: character_ask.EndedBeforeAnswer,
    )
    as "the connection ends"
  assert already_there.look(
      from: replies,
      because: "the old service's end was taken and the new one answered after it, so what either replied is here",
    )
    == Error(Nil)
    as "no one is answered"
  assert guild_store_support.held_credits(store:, number: leader.number)
    == credits - 100
  assert guild_store_support.count(
      store:,
      query: "select bank_money from guild",
    )
    == 100
  assert guild_store_support.count(
      store:,
      query: "select count(*) from guild_bank_log",
    )
    == 1
    as "the money moved once"
}

pub fn guild_service_killed_during_a_deposit_leaves_one_item_test() -> Nil {
  use <- owned_test.run(60_000)
  // The store commits the move and the service is killed before it reads the answer.
  let held = process.new_subject()
  let running =
    running(fn(answer, to_service) {
      let release = process.new_subject()
      process.send(held, release)
      let Nil = process.receive_forever(release)
      to_service(answer)
    })
  let Running(store:, settings:, leader:, guild_id:, time:, ..) = running
  list.each(
    [
      "insert into guild_bank_tab (guild_id, tab) values ("
        <> int.to_string(guild_id)
        <> ", 0)",
      "insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count, charges) overriding system value values (1001, "
        <> int.to_string(leader.number)
        <> ", 9, 1, 2, 5, 0)",
    ],
    fn(query) {
      let assert Ok(_) = pog.query(query) |> pog.execute(store.pool)
        as { "written by " <> query }
    },
  )
  let item =
    store.HeldItem(
      ..item_builder.held_item(),
      item_guid: 1001,
      item2_id: Item2Id(9),
      location: 1,
      bag_index: 2,
      stack_count: 5,
    )
  let replies = process.new_subject()
  let assert Ok(service.ToService(pid:)) =
    service.call(
      name: settings.guilds,
      message: FromCharacter(
        connection: ConnectionId(1),
        character: leader.character,
        command: guilds_rule.BankItem(
          guild: GuildId(guild_id),
          move: store.FromBag(
            held: item,
            count: 0,
            to: store.BankPlace(tab: 0, slot: 0),
          ),
          limits: store.BankItemLimits(stack: 10, daily: [1, 2, 5, 10, 25, 50]),
          account_id: leader.account,
          session_epoch: leader.epoch,
          answer_by_ms: driven_time.now(time:).monotonic_ms + beyond_the_test_ms,
        ),
      ),
      reply: process.send(replies, _),
    )
    as "the guilds service is running"
  let first =
    open_wait.selected(
      selector: process.new_selector()
        |> process.select_map(held, Ok)
        |> process.select_map(replies, Error),
      what: "the move to commit, or an answer",
    )
  let assert Ok(release) = first
    as "the move commits before the service answers"
  let ended = process.monitor(pid)
  process.kill(pid)
  let _reason =
    ask_support.ended(watched: ended, what: "the killed service to end")
  let new = ask_support.await_new_pid(name: settings.guilds, not: pid)
  process.send(release, Nil)
  mailbox_support.settled(new)

  // The asker's call ends with no answer, on which its connection ends.
  assert already_there.look(
      from: replies,
      because: "the old service's end was taken and the new one answered after it, so what either replied is here",
    )
    == Error(Nil)
    as "no one is answered"
  // What a new login reads: the item once, in the bank, as the store committed it.
  let held_in = fn(table) {
    guild_store_support.count(
      store:,
      query: "select count(*)::bigint from "
        <> table
        <> " where item_guid = 1001",
    )
  }
  assert #(held_in("character_item"), held_in("guild_bank_item")) == #(0, 1)
}
