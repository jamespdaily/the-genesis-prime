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
import genesis_prime/data/message/guild_result_notice
import genesis_prime/platform/guilds/guilds_rule.{type Addressed}
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, GuildId, GuildRank,
}
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/otp/static_supervisor as supervisor
import gleam/string
import platform/store/account_store_support.{type Store}
import pog
import root/ask_support
import support/driven_time
import support/login_support
import tools/open_wait
import tools/owned_test

const realm = 1

const now_unix_ms = 1_700_000_000_000

/// The character `number` of the account, holding 150,000 credits under its current login.
fn paying(
  store store: Store,
  account account: AccountId,
  character character: CharacterId,
) -> store.SessionEpoch {
  let #(epoch, _) =
    account_store_support.login(store:, account:, character_id: character)
  let assert Ok(epoch) = store.session_epoch(epoch)
  let _saved =
    account_store_support.ask(
      store:,
      request: store.Items(store.SetCurrency(
        account_id: account,
        character_id: character,
        session_epoch: epoch,
        currency_type_id: 1,
        held: 0,
        after: 150_000,
      )),
    )
  epoch
}

/// A guild of two members, the first its leader: the ids of the two characters and of the
/// guild.
fn a_guild_of_two(store store: Store) -> #(CharacterId, CharacterId, Int) {
  let #(account, first, second) =
    account_store_support.two_characters(store:, class_id: 4)
  let leader = store.character_id(first)
  let member = store.character_id(second)
  let epoch = paying(store:, account:, character: leader)
  let assert store.ForGuilds(store.GuildFounded(guild_id: GuildId(guild))) =
    account_store_support.ask(
      store:,
      request: store.Guilds(store.FoundGuild(
        account_id: account,
        character_id: leader,
        session_epoch: epoch,
        name: "Iron Oak",
        ranks: [
          GuildRank(rank_index: 0, name: "Leader", permissions: 0x28003ffc),
          GuildRank(rank_index: 9, name: "Member", permissions: 0x800),
        ],
        currency_type_id: 1,
        held: 150_000,
        cost: 100_000,
      )),
    )
    as "the guild is founded"
  let assert Ok(_) =
    pog.query(
      "insert into guild_member (character_id, guild_type, guild_id, rank_index) values ("
      <> int.to_string(second)
      <> ", 1, "
      <> int.to_string(guild)
      <> ", 9)",
    )
    |> pog.execute(store.pool)
    as "the second member joins"
  #(leader, member, guild)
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

pub fn guild_service_restart_gets_its_members_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(leader, member, guild_id) = a_guild_of_two(store:)
  // The service's clock is the test's: the settle's timer of 0 ms fires when the test moves it.
  let time = driven_time.new()
  let settings =
    server.Settings(
      ..login_support.servers_settings_on(time:),
      store: store.name,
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
    Player(connection: ConnectionId(number), character_id: character, level: 12)
  }
  let first = of(1, leader)
  let second = of(2, member)
  let enter = fn(state, player) {
    let #(state, effects) =
      guild.entered(state:, player:, realm_id: realm, now_ms: 0)
    told(settings:, effects:)
    driven_time.advance(time, ms: 1)
    state
  }

  let one = enter(guild.new(), first)
  let #(one, effects) = delivered(one, first, next(deliveries, to: 1))
  assert channels(effects) == [JoinChannel(GuildId(guild_id))]
  assert frame_ids(effects) == [guild_list.message_id]

  let assert Ok(old) = process.named(settings.guilds)
  process.kill(old)
  let _new = ask_support.await_new_pid(name: settings.guilds, not: old)
  // The connection's watch ends with the service, and it enters again.
  let assert Ok(#(one, effects)) =
    guild.watch_ended(
      state: one,
      player: first,
      watch: guild.service_watch,
      end: step.Crashed,
      now_ms: 0,
    )
  told(settings:, effects:)
  driven_time.advance(time, ms: 1)

  // Before the other member entered again: the leader alone is in the world.
  let #(one, effects) = delivered(one, first, next(deliveries, to: 1))
  assert channels(effects) == [] as "the channel is kept"
  assert frame_ids(effects) == [guild_joined.message_id]
  let assert Some(shown) = one.guild
  assert shown.member_count == 2 && shown.member.rank_index == 0

  // The other member enters: it gets its view, and the leader hears of it.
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
  let #(_, heard) =
    list.fold(of_connection(1), #(one, []), fn(so_far, addressed) {
      let #(state, effects) = delivered(so_far.0, first, addressed)
      #(state, list.append(so_far.1, frame_ids(effects)))
    })
  assert heard
    == [guild_member_change.message_id, guild_result_notice.message_id]
}
