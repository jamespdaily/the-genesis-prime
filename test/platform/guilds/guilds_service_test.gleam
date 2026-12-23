//// The running guilds service (`server.guilds`) over a real store: after it ends, its
//// supervisor restarts it with nothing held, and each member's connection gets its view back by
//// entering again, without leaving the guild's channel. A connection is stood in for by a
//// process in the connection registry that passes on what the service sends it, and by the
//// character's guild feature (`character/guild/guild`), stepped by the test.

import genesis_prime/character/guild/guild.{
  type Effect, type Player, type State, JoinChannel, LeaveChannel, Player, Send,
  Shell, TellGuilds,
}
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_member_change
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_result_notice
import genesis_prime/platform/guilds/guilds_rule.{type Addressed}
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{type CharacterId, GuildId}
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
import root/ask_support
import support/driven_time
import support/login_support
import support/mailbox_support
import tools/open_wait
import tools/owned_test

const realm = 1

const now_unix_ms = 1_700_000_000_000

/// A wait of the service's that no passing test reaches.
const beyond_the_test_ms = 600_000

/// A guild of two members, the first its leader: the ids of the two characters and of the
/// guild.
fn a_guild_of_two(store store: Store) -> #(CharacterId, CharacterId, Int) {
  let #(account, first, second) =
    account_store_support.two_characters(store:, class_id: 4)
  let leader = guild_store_support.founder(store:, account:, number: first)
  let guild =
    guild_store_support.founded(store:, founder: leader, name: "Iron Oak")
  guild_store_support.joins(store:, number: second, guild:)
  let GuildId(number) = guild
  #(leader.character, store.character_id(second), number)
}

/// Starts a stand-in connection of this number, which passes on what the service sends it.
fn connect(
  settings settings: server.Settings,
  number number: Int,
  deliveries deliveries: Subject(#(Int, Addressed)),
) -> Nil {
  let ready = process.new_subject()
  let registry = settings.registry
  process.spawn_unlinked(fn() {
    registry.join(registry:, connection: ConnectionId(number))
    process.send(ready, Nil)
    pass_on(registry:, number:, deliveries:)
  })
  open_wait.received(
    from: ready,
    what: "the stand-in connection to join the registry",
  )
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

pub fn guild_service_restart_gets_its_members_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(leader, member, guild_id) = a_guild_of_two(store:)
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
  connect(settings:, number: 1, deliveries:)
  connect(settings:, number: 2, deliveries:)
  let of = fn(number, character) {
    let assert Ok(session_epoch) = store.session_epoch(1) as "a login's epoch"
    Player(
      connection: ConnectionId(number),
      character_id: character,
      name: "Member",
      faction_id: 167,
      account_id: store.AccountId(number),
      session_epoch:,
      level: 12,
      path: 0,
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
  assert frame_ids(effects) == [guild_joined.message_id]
  let assert Some(shown) = one.guild
  assert shown.member_count == 2 && shown.member.rank_index == 0
  let #(two, effects) = delivered(two, second, to_two)
  assert frame_ids(effects) == [guild_joined.message_id]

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
