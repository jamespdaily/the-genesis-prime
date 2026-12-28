//// The server's supervision tree. Each part of the server is added as a
//// child, in the order it starts; children stop in the reverse order, so
//// what starts first stops last. Auth and game are each a subtree.
////
//// ```
//// server supervisor (one-for-one, 3 restarts in 10 s)
////  ├─ status supervisor (one-for-one, 3 restarts in 60 s; only with the health setting)  temporary
////  │    └─ sampler: writes the health report every 5 s    permanent
////  ├─ database pool: pog's pool, named                  permanent
////  ├─ store: factory supervisor, named                  permanent
////  │    └─ one worker per ask                            temporary
////  ├─ writers: factory supervisor, named                permanent
////  │    └─ one writer per recorded connection (recording on only)  temporary
////  ├─ hand-off: service shell + hand-off rule, named    permanent
////  ├─ sessions: service shell + sessions rule, named    permanent
////  ├─ groups supervisor (one-for-one, 3 restarts in 60 s)  temporary
////  │    └─ groups: service shell + groups rule, named     permanent
////  ├─ guilds supervisor (one-for-one, 3 restarts in 60 s)  temporary
////  │    └─ guilds: service shell + guilds rule, named     permanent
////  ├─ channels supervisor (one-for-one, 3 restarts in 60 s)  temporary
////  │    └─ channels: service shell + channels rule, named permanent
////  ├─ who supervisor (rest_for_one, 5 restarts in 60 s)  temporary
////  │    ├─ who table: the owner of the who list's ETS table, named  permanent
////  │    └─ who index: service shell + who index rule, named         permanent
////  ├─ world supervisor (rest_for_one, 3 restarts in 10 s)  permanent
////  │    ├─ creature registry: OTP's pg scope, named      permanent
////  │    ├─ unit registry: OTP's pg scope, named          permanent
////  │    ├─ Maps: the registry actor, named              permanent
////  │    ├─ creature supervisor: factory supervisor, named  permanent
////  │    │    └─ one creature per spawn a player sees in a map run: service shell + creature rule, unnamed  temporary
////  │    ├─ map supervisor: factory supervisor, named     permanent
////  │    │    └─ one map per MapId: service shell + map rule, unnamed  temporary
////  │    └─ unit supervisor: factory supervisor, named   permanent
////  │         └─ one unit per stay: service shell + unit rule, unnamed  temporary
////  ├─ login supervisor (one-for-one, 3 restarts in 10 s)  permanent
////  │    ├─ STS listener (6600): a connection shell per client
////  │    └─ auth listener (23115): a connection shell per client
////  ├─ game supervisor (rest_for_one, 3 restarts in 10 s)  permanent
////  │    ├─ registry: OTP's pg scope, named               permanent
////  │    └─ game listener (24000): a connection shell per client, each
////  │         joined to the registry under its ConnectionId
////  └─ closer: closes every listener to new sockets      permanent
//// ```
////
//// The tree stops the closer first, which closes every listener to new
//// sockets (genesis_prime/platform/socket/closer), then the game subtree, the login
//// subtree and the world subtree, before Sessions, the hand-off, the store and
//// the pool they ask, so no connection is left asking a process that has
//// stopped. The tree runs under the application's root
//// (genesis_prime/root/application), so the host's SIGTERM stops it this way. A map's ask
//// goes through Maps (genesis_prime/map/registry), which finds the map or
//// starts it; a map's address is found the same way, never started, for a
//// watch and for the ask of a leave. One directory, made once in `start` from
//// the store's, the hand-off's and Sessions' names, sends the asks of every
//// listener's rules; one `Locate` and the sessions' `Reach`, made from the
//// same names and the registry, find the processes a rule watches or sends to.
////
//// Before the tree starts, `main` loads the content tables (genesis_prime/root/content/content)
//// into persistent terms under `World.spawns`'s key, with a database pool of its
//// own: a map reads its world's spawns from the term when it starts and no process
//// queries a content table during play. The load stops the start when a row is
//// refused or the migrations differ, so no listener opens first.
////
//// What a restart rebuilds, and what a client sees:
//// - **The status supervisor** is temporary: when its sampler fails more than three times in
////   a minute it ends and is not started again, and the tree keeps every other child and its
////   restart budget. The sampler's restart starts a new generation of the report, with no busy
////   share in its first (genesis_prime/platform/health/status).
//// - **The pool** reconnects to Postgres. Asks to the store meanwhile answer
////   `Unavailable`.
//// - **The store** starts with no workers. Asks meanwhile get `NotRunning`;
////   an asker whose worker was running gets `EndedBeforeAnswer`.
//// - **The hand-off** starts with no keys. A client part-way through a login
////   is refused and logs in again; a client at the game server with a session
////   key the hand-off no longer holds is refused and disconnected, and logs in
////   again.
//// - **Sessions** starts with no slots. Each game connection watches it, so
////   each takes the end of its watch, waits a moment and claims again, and the
////   slots match the connections alive; a claim that finds Sessions not yet
////   running is made again a few times, and one it does not answer ends that
////   connection with 0x036A reason 8, as does the last of the retries, and its
////   client logs in again (genesis_prime/connection/connection). When claims of one
////   account come from several connections, in any order and across several
////   restarts, the newest login keeps the slot and each older connection ends
////   with 0x036A reason 19 (genesis_prime/platform/account_session).
//// - **Groups** (genesis_prime/platform/groups/groups_rule, which states what a client sees)
////   are held in memory, so a restart starts with none. Their supervisor is temporary: when
////   the service fails more than three times in a minute it ends and is not started again, and
////   the tree keeps every other child and its restart budget.
//// - **Maps and the maps** (genesis_prime/map/registry): a map that ends is
////   started again, empty, by the next ask for it; Maps' restart ends every
////   map and every creature. Each in-world connection watches its map, so its end
////   ends the connection with 0x036A reason 8, and its client logs in again.
//// - **The creatures** (genesis_prime/unit/creature/creature, `creature_supervisor`,
////   `creature_registry`): a map has a creature started at a spawn of its
////   world when a player first sees the spawn, watches it, and stops it when no
////   player has seen it for the idle stop. A creature that crashes is replaced by
////   the map as a new unit after a delay if a player sees the spawn then, and
////   every player is told the old unit is gone; a map run that ends ends its
////   creatures, which watch it by the pid it started them with. The creature supervisor sits after Maps and before the
////   map supervisor, so its restart ends every map, the units with them, and every creature, and the
////   registry's, before them all, ends the same; a creature that fails to start
////   leaves its spawn empty for the run, with an error line.
//// - **The units** (genesis_prime/unit/process, `unit/supervisor`, `unit/registry`): the
////   unit supervisor starts one unit for each stay when a map's `StartUnit` is carried out; the
////   unit registry before Maps finds it by its `Unit` address. A unit is temporary: one that
////   ends is not restarted, and its host takes the end of its watch. The unit supervisor is the
////   world subtree's last child, after the map supervisor: the restart of the unit registry, Maps,
////   the creature supervisor or the map supervisor ends every map and every unit, and the unit
////   supervisor's ends every unit and leaves the maps standing. The order is the stop order
////   reversed: a stop of the subtree ends the units first, each sends `MapEnded` while its map
////   still runs, and the maps' late ends reach units that have stopped. The restart window
////   between the stop and the start of the subtree can meet a join that finds no unit supervisor
////   (`UnitFailedToStart`, answered to the player). Each host's connection survives (the game
////   subtree is a sibling of the world's) and ends its player's stay with reason 8.
//// - **The registry** (the `pg` scope) starts with no members, so no
////   connection could be found. It is the game subtree's first child under
////   `rest_for_one`, so its restart also restarts the game listener: every
////   game client is dropped and logs in again, and Sessions frees each
////   slot as its connection ends. A restart of the game listener alone leaves
////   the registry as it is; the scope drops each member that ended.
//// - **A listener** restarts with no connections: each client connected to it
////   is dropped and logs in again.
//// - **The login supervisor** restarts one listener at a time, so a fault in
////   the STS listener leaves the auth listener's clients connected. A listener
////   that fails three times in ten seconds ends the supervisor, which rebuilds
////   both listeners with no connections; the server supervisor counts that as
////   one of its own restarts.
//// - **The game supervisor** restarts its listener the same way: its clients
////   are dropped and play from the login again, and a fault in it leaves the
////   login's clients as they are. It is `rest_for_one` for the registry's
////   sake, above, so the registry's restart ends the listener first. Its limit is the login's: three in ten
////   seconds, the same as the server's, so a listener that cannot stay up ends
////   the subtree after three tries, and the subtree ends the node after three.
////   A subtree's shutdown time is infinity, since its children are listeners
////   that each give their connections `connection_shutdown_ms`.

import genesis_prime/character/friendship/friend_status
import genesis_prime/character/quest/objective
import genesis_prime/character/residence/skyplot_property
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/connection/tell_route
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id
import genesis_prime/data/world/terrain
import genesis_prime/map/map
import genesis_prime/map/message as map_message
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/account_session
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/channels/channels_service
import genesis_prime/platform/group_registry.{type Scope}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/guilds/guilds_service
import genesis_prime/platform/hand_off
import genesis_prime/platform/health/health
import genesis_prime/platform/health/status
import genesis_prime/platform/login/auth_connection
import genesis_prime/platform/login/sts_connection
import genesis_prime/platform/recording/recorder.{type WireRecorder}
import genesis_prime/platform/recording/writer.{type Writer}
import genesis_prime/platform/service/service.{
  type Call, type Locate, type Reach, type Sent, TellCall,
}
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/socket/closer
import genesis_prime/platform/socket/exchange.{
  AskGame, AskHandOff, AskSessions, AskStore, FromGame, FromHandOff,
  FromSessions, FromStore,
} as _
import genesis_prime/platform/socket/listener.{Listener}
import genesis_prime/platform/socket/registry.{type Registry}
import genesis_prime/platform/socket/script.{type Players, type Scripts}
import genesis_prime/platform/socket/shell as connection_shell
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{type ConnectionRule, type Now, LogError}
import genesis_prime/platform/step/watch
import genesis_prime/platform/store/worker.{type Job}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/platform/who_index
import genesis_prime/platform/who_table
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/root/content/game_number as content_game_number
import genesis_prime/root/content/public_event as content_public_event
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/chat/who.{type WhoPlayer}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/unit/move_stamp
import genesis_prime/unit/creature/creature
import genesis_prime/unit/creature/creature_registry.{type CreatureRegistry}
import genesis_prime/unit/creature/creature_supervisor
import genesis_prime/unit/exchange.{
  type Answer, type Message, type Request, type StaySent, AskFriends, AskGuilds,
  AskMap, AskMapRun, AskPresence, AskTrades, FromFriends, FromGuilds, FromMap,
  FromPresence, FromTrades, ReadWho, SentByChannels, SentByChat, SentByFoe,
  SentByFriend, SentByGather, SentByGroupPeer, SentByGroups, SentByGuildPeer,
  SentByGuilds, SentByKill, SentByLine, SentByMap, SentByPeer, SentByPlayer,
  SentByPushOff, SentBySessions, SentByTarget, SentByTrades, SentByWho,
  SentToCharacter, SentToLink, TellChannels, TellChat, TellFriend, TellGroupPeer,
  TellGroups, TellGuildPeer, TellGuilds, TellMap, TellMove, TellTrader,
  TellTrades, TellUnit, TellWhoIndex,
}
import genesis_prime/unit/mail as unit_mail
import genesis_prime/unit/registry.{type UnitRegistry} as unit_registry
import genesis_prime/unit/start
import genesis_prime/unit/supervisor as unit_supervisor
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/dict
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/static_supervisor as supervisor
import gleam/otp/supervision
import gleam/result
import pog

/// The names and settings the tree's children are started with, made once
/// at start.
pub type Settings {
  Settings(
    /// pog's pool, with its name and the database it connects to.
    pool: pog.Config,
    /// The store's factory supervisor.
    store: Name(factory_supervisor.Message(Job, Nil)),
    /// The hand-off service.
    hand_off: Name(Call(hand_off.Message, hand_off.Answer)),
    /// How often the tree may restart a child before it gives up.
    tree_restarts: Restarts,
    /// How long the hand-off has to stop.
    hand_off_shutdown_ms: Int,
    /// The writer supervisor, whose children are the writers of the recorded connections.
    writers: Name(writer.WriterSupervisor),
    /// How long a writer has to stop.
    writer_shutdown_ms: Int,
    /// How long a shell that calls a writer waits for its answer before it takes the recording
    /// as failed.
    writer_answer_ms: Int,
    /// The sessions service.
    sessions: Name(Call(account_session.Message, account_session.Outgoing)),
    /// How long Sessions has to stop.
    sessions_shutdown_ms: Int,
    /// The groups service.
    groups: Name(Call(groups_rule.Message, groups_rule.Addressed)),
    /// How long the groups service has to stop.
    groups_shutdown_ms: Int,
    /// The guilds service.
    guilds: Name(Call(guilds_rule.Message, guilds_rule.Addressed)),
    /// How long the guilds service has to stop.
    guilds_shutdown_ms: Int,
    /// How long the guilds service waits (`guilds_rule.Settings`).
    guilds_limits: guilds_rule.Settings,
    /// The custom chat channels service.
    channels: Name(Call(channels_rule.Message, channels_rule.Addressed)),
    /// How long the channels service has to stop.
    channels_shutdown_ms: Int,
    /// How long the channels service waits (`channels_rule.Settings`).
    channels_limits: channels_rule.Settings,
    /// The trades service's name, which connections' watches find it by.
    trades: Name(Call(trades_rule.Message, trades_rule.Delivery)),
    trades_shutdown_ms: Int,
    /// Where the game connections are found, made once with
    /// `registry.new`.
    registry: Registry(Message),
    /// The clock the hand-off, Sessions, the maps and the creatures take
    /// each input's time from, and the scheduler their timers start on:
    /// `service_shell.real_time()` on a server, a driven clock's in a test.
    service_time: service_shell.ServiceTime,
    /// The who list's subtree: the table and the index.
    who: Who,
    /// The world subtree: Maps and the map supervisor.
    world: World,
    /// How long a write may wait for a client's socket, on every listener.
    send_deadline_ms: Int,
    /// How long a connection has to stop once the server stops, on every
    /// listener.
    connection_shutdown_ms: Int,
    /// The login's two listeners.
    login: Login,
    /// The game server's listener. Its rule's settings are a function that each connection
    /// calls once, as it starts, to make its settings. Ranch copies a listener's options out of
    /// its ETS table into every connection, so they hold no content: the server's function
    /// holds the content's key and the small values, and the content it reads stays in its
    /// persistent terms.
    game: Served(fn() -> game_connection.Settings),
    /// The health report's sampler: `None` writes no report. The status supervisor that holds
    /// the sampler starts first, so it stops last.
    health: Option(health.Settings),
  )
}

/// How often a supervisor may restart its children before it gives up: more
/// than `intensity` restarts within `period_s` seconds end it.
pub type Restarts {
  Restarts(intensity: Int, period_s: Int)
}

/// The who list's subtree: its two names and the times that bound its start.
pub type Who {
  Who(
    /// The table's actor, which owns the who list's ETS table; the table is named by the same
    /// atom (genesis_prime/platform/who_table).
    table: Name(who_table.Command(WhoPlayer)),
    /// The index service, which keeps the rows and watches their connections.
    index: Name(
      Call(who_index.Message(WhoPlayer), who_index.Outgoing(WhoPlayer)),
    ),
    /// How long the index has to stop.
    index_shutdown_ms: Int,
    /// How long a start of the index waits for the table's rows. It ends a start that finds the
    /// table silent, and the supervisor counts that as a restart; a supervisor of children has
    /// no shutdown time, so this also bounds how long a stop of the tree waits on a restart.
    rows_call_ms: Int,
  )
}

/// The world subtree's names and settings.
pub type World {
  World(
    /// Maps, the registry that finds and starts maps.
    maps: Name(world_map_registry.Message),
    /// The map supervisor, whose children are the maps.
    map_supervisor: Name(world_map_registry.MapSupervisor),
    /// How long a watch's call to Maps may take; an ask's call ends at the
    /// ask's own deadline.
    maps_call_ms: Int,
    /// How long a map has to stop.
    map_shutdown_ms: Int,
    /// Where the creatures are found, made once with `creature_registry.new`.
    creatures: CreatureRegistry,
    /// How the maps reach what they send to: the reach the world builds in, and the reach a
    /// map's shell uses. The identity in a running server; a test of what a viewer is
    /// written under a late map puts in a reach that holds a connection's sends back, in the
    /// order the map sent them.
    maps_reach: fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing),
    /// The scope that types what a creature tells its map: the creature holds its
    /// map's run and tells it with `group_registry.deliver_to`, and the map's shell
    /// takes what the scope's type names (`service_shell.ToldThrough`). Made once
    /// with `group_registry.new`; nothing joins it.
    map_tells: Scope(Call(map_message.Message, map_message.Outgoing)),
    /// The creature supervisor, whose children are the creatures.
    creature_supervisor: Name(creature_supervisor.CreatureSupervisor),
    /// How long a creature has to stop.
    creature_shutdown_ms: Int,
    /// Where the units are found, made once with `unit_registry.new`.
    units: UnitRegistry,
    /// The unit supervisor, whose children are the units.
    unit_supervisor: Name(unit_supervisor.UnitSupervisor),
    /// How long a unit has to stop and give its last report.
    unit_shutdown_ms: Int,
    /// How long a unit that has not begun waits for its `Begin` before it stops.
    unit_entry_deadline_ms: Int,
    /// How long a creature that no player sees keeps running, and how often
    /// each map looks for one: the idle stop and the sweep of the map's rule.
    idle_stop_ms: Int,
    sweep_ms: Int,
    /// The key the content load put each world's spawns under
    /// (genesis_prime/root/content/spawn): a map reads its world's term when it
    /// starts, and a creature reads its spawn from it, with no query during play.
    spawns: table_store.Key,
  )
}

/// The login's listeners: the STS server and the auth server, each a Ranch
/// listener whose connections run their rule in a connection shell
/// (genesis_prime/platform/socket/listener). Both start after the hand-off and the
/// store they ask, so they stop first.
pub type Login {
  Login(
    sts: Served(sts_connection.Settings),
    auth: Served(auth_connection.Settings),
  )
}

/// One listener: its name in Ranch, unique on the node and made once with
/// `process.new_name`, the port it listens on (0 for one the system picks),
/// the most connections it holds at once (`genesis_prime/platform/socket/listener`),
/// the settings its rule is made with, where the bytes of each connection's
/// socket are recorded (`wire_recorder`), `None` unless GENESIS_RECORD_DIR turns
/// recording on (genesis_prime/root/sitting), and where each accepted connection gets its script, its seed, the time of
/// each input and its timers (`scripts`): the server's own in the server
/// (`script.operating_system`), each connection's recorded one in a replay;
/// and where a second shell of a connection's player gets its script by the
/// connection's accept ordinal (`players`).
pub type Served(settings) {
  Served(
    listener: Name(Nil),
    port: Int,
    max_connections: Int,
    settings: settings,
    wire_recorder: Option(WireRecorder),
    scripts: Scripts,
    players: Players,
  )
}

/// How a rule's ask reaches the process it names, and how its answer comes
/// back as the answer type of every connection rule. It is given the ask's
/// deadline, so a lookup on the way (Maps') ends by it.
type Directory =
  fn(Request, Deadline, fn(Answer) -> Nil) -> Result(Sent, Nil)

/// Starts the tree. A child that fails more often than the settings'
/// `tree_restarts` allow (the server's are three times in ten seconds) does not
/// recover by restarting, so the tree gives up, the node stops, and the host
/// starts it again.
pub fn start(
  settings settings: Settings,
) -> actor.StartResult(supervisor.Supervisor) {
  let directory = directory(settings)
  supervisor.new(supervisor.OneForOne)
  |> supervisor.restart_tolerance(
    intensity: settings.tree_restarts.intensity,
    period: settings.tree_restarts.period_s,
  )
  |> with_status(settings.health)
  |> supervisor.add(
    pog.supervised(settings.pool)
    |> supervision.restart(supervision.Permanent),
  )
  |> supervisor.add(worker.supervised(
    name: settings.store,
    pool: pog.named_connection(settings.pool.pool_name),
  ))
  |> supervisor.add(writer.supervisor(
    name: settings.writers,
    shutdown_ms: settings.writer_shutdown_ms,
  ))
  |> supervisor.add(service_shell.supervised(
    name: settings.hand_off,
    settings: service_shell.Settings(
      rule: hand_off.rule(),
      reach: service.watch_only(locate: locate(settings)),
      directory: service.no_asks,
      shutdown_ms: settings.hand_off_shutdown_ms,
      found_at: None,
      time: settings.service_time,
    ),
  ))
  |> supervisor.add(service_shell.supervised(
    name: settings.sessions,
    settings: service_shell.Settings(
      rule: account_session.rule(),
      reach: connection_reach(settings, fn(_to, message) {
        Ok(SentBySessions(message))
      }),
      directory: service.no_asks,
      shutdown_ms: settings.sessions_shutdown_ms,
      found_at: None,
      time: settings.service_time,
    ),
  ))
  |> supervisor.add(groups(settings))
  |> supervisor.add(guilds(settings))
  |> supervisor.add(channels(settings))
  |> supervisor.add(trades(settings))
  |> supervisor.add(who(settings))
  |> supervisor.add(world(settings))
  |> supervisor.add(login(settings, directory))
  |> supervisor.add(game(settings, directory))
  |> supervisor.add(
    closer.supervised([
      settings.login.sts.listener,
      settings.login.auth.listener,
      settings.game.listener,
    ]),
  )
  |> supervisor.start
}

/// The tree's first child when the health setting is given: it starts before everything else and
/// so stops after it.
fn with_status(
  builder: supervisor.Builder,
  health: Option(health.Settings),
) -> supervisor.Builder {
  case health {
    Some(settings) -> supervisor.add(builder, status.supervised(settings))
    None -> builder
  }
}

/// How a rule's ask reaches the process it names: to the store by its name,
/// to the hand-off and Sessions by theirs, and to a map through Maps, which
/// finds it or starts it by the ask's deadline (`AskMap`), or only finds the
/// run the ask names and never starts a map (`AskMapRun`); the who table and the registry answer
/// at once whether a character is to be seen online (`AskPresence`); each answer is wrapped in the
/// answer type of every connection rule (`FromStore`, `FromHandOff`,
/// `FromSessions`, `FromMap`). Made once at start; it holds the names, not
/// the settings.
pub fn directory(settings: Settings) -> Directory {
  let store = settings.store
  let hand_off = settings.hand_off
  let sessions = settings.sessions
  let maps_name = settings.world.maps
  fn(request: Request, due: Deadline, reply: fn(Answer) -> Nil) {
    case request {
      AskStore(request:) ->
        worker.ask(store, request, due, fn(answer) { reply(FromStore(answer)) })
      AskHandOff(message:) ->
        service.call(hand_off, message, fn(answer) {
          reply(FromHandOff(answer))
        })
      AskSessions(message:) ->
        service.call(sessions, message, fn(answer) {
          reply(FromSessions(answer))
        })
      AskGame(AskMap(map:, message:)) ->
        world_map_registry.find_or_start(
          maps_name,
          map,
          deadline.ends_at_ms(due),
        )
        |> result.try(fn(found) {
          service.call_subject(found.subject, message, fn(answer) {
            reply(FromGame(FromMap(answer)))
          })
        })
      AskGame(AskMapRun(map:, incarnation:, message:)) ->
        world_map_registry.ask_run(
          maps: maps_name,
          map:,
          incarnation:,
          message:,
          deadline_ms: deadline.ends_at_ms(due),
          reply: fn(answer) { reply(FromGame(FromMap(answer))) },
        )
      AskGame(exchange.AskRunning(map:, message:)) ->
        world_map_registry.ask_any(
          maps: maps_name,
          map:,
          message:,
          deadline_ms: deadline.ends_at_ms(due),
          reply: fn(answer) { reply(FromGame(FromMap(answer))) },
        )
      AskGame(AskPresence(folded_name:, read_as:)) -> {
        // The who row first, as the asker is shown it, and then the registry's own group: a
        // connection is in it from the player's entry to its end. The answer is in the asker's
        // mailbox before the ask's wait starts, and the asker is the target, which cannot end
        // before it reads it.
        let found =
          option.map(read_as, fn(read_as) {
            who_table.look_up(settings.who.table, read_as.asker, [
              read_as.target,
            ])
            |> result.replace_error(Nil)
          })
        let connected =
          result.is_ok(registry.find_named(settings.registry, folded_name))
        let online = case found {
          Some(found) -> friend_status.presence_online(found:, connected:)
          None -> connected
        }
        reply(FromGame(FromPresence(online:)))
        Ok(service.ToService(pid: process.self()))
      }
      AskGame(AskFriends(asker:, named:)) -> {
        // As the presence lookup: read in the asker's own process, so the answer is in its
        // mailbox before the ask's wait starts.
        let found =
          case named {
            who_table.Characters(ids:) ->
              who_table.look_up(settings.who.table, asker, ids)
            who_table.Accounts(ids:) ->
              who_table.look_up_accounts(settings.who.table, asker, ids)
          }
          |> result.replace_error(Nil)
        reply(FromGame(FromFriends(found:)))
        Ok(service.ToService(pid: process.self()))
      }
      AskGame(AskTrades(message:)) ->
        service.call(settings.trades, message, fn(delivery) {
          reply(FromGame(FromTrades(delivery)))
        })
      AskGame(AskGuilds(message:)) ->
        service.call(settings.guilds, message, fn(addressed) {
          reply(FromGame(FromGuilds(addressed.delivery)))
        })
      AskGame(TellMap(..))
      | AskGame(TellMove(..))
      | AskGame(TellChat(..))
      | AskGame(TellFriend(..))
      | AskGame(TellGroups(..))
      | AskGame(TellGuilds(..))
      | AskGame(TellChannels(..))
      | AskGame(TellGroupPeer(..))
      | AskGame(TellGuildPeer(..))
      | AskGame(TellTrades(..))
      | AskGame(TellTrader(..))
      | AskGame(TellUnit(..))
      | AskGame(TellWhoIndex(..))
      | AskGame(ReadWho(..)) -> Error(Nil)
    }
  }
}

/// How a shell finds the process an address names, for a `Watch`: a service,
/// Maps or the store by its name, a connection in the registry, and the run of
/// a map that Maps finds without starting it.
pub fn locate(settings: Settings) -> Locate {
  let store = settings.store
  let hand_off = settings.hand_off
  let sessions = settings.sessions
  let registry = settings.registry
  fn(address: step.Address) {
    case address {
      step.Sessions -> process.named(sessions)
      step.HandOff -> process.named(hand_off)
      step.Store -> process.named(store)
      step.Connection(connection:) -> registry.find(registry, connection)
      step.CharacterNamed(folded_name:) ->
        registry.find_named(registry, folded_name)
      step.ZoneChannel(..)
      | step.RealmChannel(..)
      | step.GuildChannel(..)
      | step.HomeVisitors(..)
      | step.CustomChannel(..) -> Error(Nil)
      step.Unit(address: unit) -> unit_registry.find(settings.world.units, unit)
      step.Creature(map:, incarnation:, unit_id:, life:) ->
        creature_registry.find(
          settings.world.creatures,
          map:,
          incarnation:,
          unit_id:,
          life:,
        )
      step.Maps -> process.named(settings.world.maps)
      step.WhoIndex -> process.named(settings.who.index)
      step.WhoTable -> process.named(settings.who.table)
      step.Groups -> process.named(settings.groups)
      step.Guilds -> process.named(settings.guilds)
      step.Channels -> process.named(settings.channels)
      step.Trades -> process.named(settings.trades)
      step.Map(map:, incarnation:) ->
        find_run(settings:, map:, incarnation:)
        |> result.map(fn(found) { found.pid })
    }
  }
}

/// The run of the map with this incarnation, which Maps finds and never
/// starts, in the time a watch's call to Maps may take. One lookup serves both
/// the pid a watch monitors and the subject a tell goes to.
fn find_run(
  settings settings: Settings,
  map map: MapId,
  incarnation incarnation: Int,
) -> Result(world_map_registry.MapProcess, Nil) {
  world_map_registry.find(
    settings.world.maps,
    map,
    incarnation,
    deadline_ms: runtime.now().monotonic_ms + settings.world.maps_call_ms,
  )
  |> result.replace_error(Nil)
}

/// How a game or login connection's shell finds the process a `Watch` names,
/// with the way to tell it when the rule tells it: the run of a map is found
/// once, and the way to tell it (`TellMap` of a `Moved`) comes with the pid the watch
/// monitors; the connection that holds a character's name is found in the
/// registry, and told a chat tell (`TellChat`) through it; the groups service
/// is told (`TellGroups`) through the process the watch found. A zone channel is never
/// watched, and any other address has no process that takes a tell.
fn connection_locate(
  settings: Settings,
) -> fn(step.Address) -> Result(watch.Found(fn(Request) -> Nil), Nil) {
  let pids = locate(settings)
  fn(address: step.Address) {
    case address {
      step.Map(map:, incarnation:) ->
        find_run(settings:, map:, incarnation:)
        |> result.map(fn(found) {
          watch.Tellable(pid: found.pid, sender: tell_the_run(
            subject: found.subject,
            request: _,
          ))
        })
      step.CharacterNamed(folded_name:) ->
        registry.find_named(settings.registry, folded_name)
        |> result.map(fn(pid) {
          watch.Tellable(pid:, sender: tell_the_connection(pid:, request: _))
        })
      step.Groups ->
        pids(address)
        |> result.map(fn(pid) {
          watch.Tellable(pid:, sender: tell_groups(
            holder: pid,
            name: settings.groups,
            request: _,
          ))
        })
      step.Guilds ->
        pids(address)
        |> result.map(fn(pid) {
          watch.Tellable(pid:, sender: tell_guilds(
            holder: pid,
            name: settings.guilds,
            request: _,
          ))
        })
      step.Channels ->
        pids(address)
        |> result.map(fn(pid) {
          watch.Tellable(pid:, sender: tell_channels(
            holder: pid,
            name: settings.channels,
            request: _,
          ))
        })
      step.Trades ->
        pids(address)
        |> result.map(fn(pid) {
          watch.Tellable(pid:, sender: tell_trades(
            holder: pid,
            name: settings.trades,
            request: _,
          ))
        })
      step.Sessions
      | step.HandOff
      | step.Store
      | step.Maps
      | step.ZoneChannel(..)
      | step.RealmChannel(..)
      | step.GuildChannel(..)
      | step.HomeVisitors(..)
      | step.CustomChannel(..)
      | step.WhoIndex
      | step.WhoTable
      | step.Creature(..)
      | step.Unit(..)
      | step.Connection(..) -> pids(address) |> result.map(watch.Watched)
    }
  }
}

/// Tells the connection a watch on a character's name found what the request
/// says, a chat tell, which its shell takes as a `SentByChat` message. Any other
/// request is no tell to a connection by name: a rule that tells one has a bug,
/// logged as an error, and nothing is sent.
fn tell_the_connection(pid pid: process.Pid, request request: Request) -> Nil {
  case tell_route.kind_of(request:) {
    tell_route.ChatTellKind(tell:) ->
      registry.deliver_to(pid, SentByChat(tell:))
    tell_route.FriendTellKind(tell:) ->
      registry.deliver_to(pid, SentByFriend(tell:))
    tell_route.GroupPeerTellKind(tell:) ->
      registry.deliver_to(pid, SentByGroupPeer(tell:))
    tell_route.GuildPeerTellKind(tell:) ->
      registry.deliver_to(pid, SentByGuildPeer(tell:))
    tell_route.GroupsTellKind(..)
    | tell_route.GuildsTellKind(..)
    | tell_route.ChannelsTellKind(..)
    | tell_route.TradesTellKind(..)
    | tell_route.TraderTellKind(..)
    | tell_route.UnitTellKind(..)
    | tell_route.MapJoinKind(..)
    | tell_route.WhoIndexTellKind(..)
    | tell_route.WhoReadKind(..)
    | tell_route.OtherKind ->
      runtime.log(
        LogError,
        "a rule told a connection by name something other than a chat, friend, group or guild tell",
        step.no_one,
      )
  }
}

/// Tells the groups service that a watch found what a connection's `TellGroups` says. One that
/// has ended drops it, even when a new one holds the name, and the rule takes the end of its
/// watch. Any other request is no tell to the service: a rule that tells one has a bug, logged
/// as an error, and nothing is sent.
pub fn tell_groups(
  holder holder: process.Pid,
  name name: Name(Call(groups_rule.Message, groups_rule.Addressed)),
  request request: Request,
) -> Nil {
  tell_service(
    holder:,
    name:,
    told: service_tell(request:).groups,
    of: "groups",
  )
}

/// Tells the trades service that a watch found what a connection's `TellTrades` says, as
/// `tell_groups` does for the groups service.
pub fn tell_trades(
  holder holder: process.Pid,
  name name: Name(Call(trades_rule.Message, trades_rule.Delivery)),
  request request: Request,
) -> Nil {
  tell_service(
    holder:,
    name:,
    told: service_tell(request:).trades,
    of: "trades",
  )
}

/// The message a request carries to each service that takes a connection's tells: at most one
/// is there.
type ServiceTell {
  ServiceTell(
    groups: Option(groups_rule.Message),
    trades: Option(trades_rule.Message),
    guilds: Option(guilds_rule.Message),
    channels: Option(channels_rule.Message),
  )
}

const no_service_tell =
  ServiceTell(groups: None, trades: None, guilds: None, channels: None)

/// The service message of a request. The one place that says which kind of tell goes to which
/// service.
fn service_tell(request request: Request) -> ServiceTell {
  case tell_route.kind_of(request:) {
    tell_route.GroupsTellKind(message:) ->
      ServiceTell(..no_service_tell, groups: Some(message))
    tell_route.TradesTellKind(message:) ->
      ServiceTell(..no_service_tell, trades: Some(message))
    tell_route.GuildsTellKind(message:) ->
      ServiceTell(..no_service_tell, guilds: Some(message))
    tell_route.ChannelsTellKind(message:) ->
      ServiceTell(..no_service_tell, channels: Some(message))
    tell_route.ChatTellKind(..)
    | tell_route.FriendTellKind(..)
    | tell_route.GroupPeerTellKind(..)
    | tell_route.GuildPeerTellKind(..)
    | tell_route.TraderTellKind(..)
    | tell_route.UnitTellKind(..)
    | tell_route.MapJoinKind(..)
    | tell_route.WhoIndexTellKind(..)
    | tell_route.WhoReadKind(..)
    | tell_route.OtherKind -> no_service_tell
  }
}

/// Sends the service named `name` what a rule told it; `None` for a request that is no
/// message of that service.
fn tell_service(
  holder holder: process.Pid,
  name name: Name(Call(message, delivery)),
  told told: Option(message),
  of kind: String,
) -> Nil {
  case told {
    Some(message) ->
      service.send_to_holder(holder:, name:, message: TellCall(message:))
    None ->
      runtime.log(
        LogError,
        "a rule told the "
          <> kind
          <> " service something that is no "
          <> kind
          <> " message",
        step.no_one,
      )
  }
}

/// Tells the guilds service that a watch found what a connection's `TellGuilds` says, as
/// `tell_groups` does.
pub fn tell_guilds(
  holder holder: process.Pid,
  name name: Name(Call(guilds_rule.Message, guilds_rule.Addressed)),
  request request: Request,
) -> Nil {
  tell_service(
    holder:,
    name:,
    told: service_tell(request:).guilds,
    of: "guilds",
  )
}

/// Tells the channels service that a watch found what a connection's `TellChannels` says, as
/// `tell_groups` does.
pub fn tell_channels(
  holder holder: process.Pid,
  name name: Name(Call(channels_rule.Message, channels_rule.Addressed)),
  request request: Request,
) -> Nil {
  tell_service(
    holder:,
    name:,
    told: service_tell(request:).channels,
    of: "channels",
  )
}

/// Tells the run of a map what the request says: that a player moved, is
/// ready, entered or left stealth, or died or woke. Any other request is an ask, which a tell never carries: a rule that
/// tells one has a bug, logged as an error, and nothing is sent.
pub fn tell_the_run(
  subject subject: Subject(Call(map_message.Message, map_message.Outgoing)),
  request request: Request,
) -> Nil {
  case unit_tell.told_to_the_map(request:) {
    Ok(told) -> {
      let _sent = service.tell_subject(subject, map_message.Tells(told:))
      Nil
    }
    Error(Nil) ->
      runtime.log(
        LogError,
        "a rule told a map something other than a move, which a map takes only by an ask",
        step.no_one,
      )
  }
}

/// How a connection's shell sends a request to another connection by address
/// (`Tell` to a `Connection`) or to every connection of a zone channel (`Tell` to
/// a `ZoneChannel`): a player's move (`TellMove`) goes through the
/// registry as `SentByMove` to the viewer's `Unit`, and a chat tell
/// between characters (`TellChat`) as `SentByChat`, by the
/// same reach the services' sends take (`connection_reach`). The who list's index is sent its
/// tell and its table is read for the connection that asks (`tell_the_who_index`,
/// `read_who_table`). Any other request is no
/// tell to a connection: a rule that sends one has a bug, logged as an error, and nothing
/// is sent. A creature is told by its map alone (`map_reach`).
fn connection_deliver(
  settings: Settings,
) -> fn(step.Address, Request) -> Result(Nil, Nil) {
  fn(to: step.Address, request: Request) {
    case to {
      step.Unit(address:) ->
        tell_a_unit(units: settings.world.units, address:, request:)
      step.WhoIndex -> tell_the_who_index(settings.who.index, request)
      step.WhoTable ->
        read_who_table(settings.who.table, request)
        |> result.map(registry.deliver_to(process.self(), _))
      step.Connection(..)
      | step.ZoneChannel(..)
      | step.RealmChannel(..)
      | step.GuildChannel(..)
      | step.HomeVisitors(..)
      | step.CustomChannel(..)
      | step.Sessions
      | step.HandOff
      | step.Store
      | step.Maps
      | step.Map(..)
      | step.Creature(..)
      | step.CharacterNamed(..)
      | step.Groups
      | step.Guilds
      | step.Channels
      | step.Trades ->
        tell_a_connection(registry: settings.registry, to:, request:)
    }
  }
}

/// Carries out one `Tell` of a connection's rule to the who index: a send by its name with no
/// watch, so a tell that finds no index is dropped (genesis_prime/platform/who_index says what
/// heals it).
/// `Error(Nil)` for that and for a request that is no tell of the index (an error line).
pub fn tell_the_who_index(
  index index: Name(
    Call(who_index.Message(WhoPlayer), who_index.Outgoing(WhoPlayer)),
  ),
  request request: Request,
) -> Result(Nil, Nil) {
  case tell_route.kind_of(request:) {
    tell_route.WhoIndexTellKind(message:) ->
      service.send_by_name(name: index, message: TellCall(message:))
      |> result.replace(Nil)
    tell_route.ChatTellKind(..)
    | tell_route.FriendTellKind(..)
    | tell_route.GroupPeerTellKind(..)
    | tell_route.GuildPeerTellKind(..)
    | tell_route.GroupsTellKind(..)
    | tell_route.GuildsTellKind(..)
    | tell_route.ChannelsTellKind(..)
    | tell_route.TradesTellKind(..)
    | tell_route.TraderTellKind(..)
    | tell_route.UnitTellKind(..)
    | tell_route.MapJoinKind(..)
    | tell_route.WhoReadKind(..)
    | tell_route.OtherKind -> {
      runtime.log(
        LogError,
        "a rule told the who index something that is no tell of it",
        step.no_one,
      )
      Error(Nil)
    }
  }
}

/// Carries out a connection's `ReadWho` in the calling process, straight from the table, so that
/// a /who waits on no other process: the message the connection takes, which holds
/// `Error(Nil)` when there is no table. `Error(Nil)` for a request that is no read of the table
/// (an error line).
pub fn read_who_table(
  table table: Name(who_table.Command(WhoPlayer)),
  request request: Request,
) -> Result(Message, Nil) {
  case tell_route.kind_of(request:) {
    tell_route.WhoReadKind(asker:, request:, conditions:) ->
      Ok(SentByWho(
        asker:,
        request:,
        found: who_table.select(table, asker.character_id, conditions)
          |> result.replace_error(Nil),
      ))
    tell_route.ChatTellKind(..)
    | tell_route.FriendTellKind(..)
    | tell_route.GroupPeerTellKind(..)
    | tell_route.GuildPeerTellKind(..)
    | tell_route.GroupsTellKind(..)
    | tell_route.GuildsTellKind(..)
    | tell_route.ChannelsTellKind(..)
    | tell_route.TradesTellKind(..)
    | tell_route.TraderTellKind(..)
    | tell_route.UnitTellKind(..)
    | tell_route.MapJoinKind(..)
    | tell_route.WhoIndexTellKind(..)
    | tell_route.OtherKind -> {
      runtime.log(
        LogError,
        "a rule told the who table something that is no read of it",
        step.no_one,
      )
      Error(Nil)
    }
  }
}

/// Carries out one `Tell` of a connection's rule to a unit through the unit registry
/// (`tell_route.told_to_a_unit`): `Error(Nil)` for a request that is no tell to a unit (an error
/// line, nothing sent) and for a unit that is not running (a tell to a gone process is dropped).
pub fn tell_a_unit(
  units units: UnitRegistry,
  address address: UnitAddress,
  request request: Request,
) -> Result(Nil, Nil) {
  case tell_route.told_to_a_unit(request:) {
    Ok(#(mail, Some(stamp))) ->
      unit_registry.tell_stamped(units, address, mail, stamp)
    Ok(#(mail, None)) -> unit_registry.tell(units, address, mail)
    Error(Nil) -> {
      runtime.log(
        LogError,
        "a rule told a unit something that is no tell to a unit",
        step.no_one,
      )
      Error(Nil)
    }
  }
}

/// Carries out one `Tell` of a connection's rule to a connection or a unit (see
/// `connection_deliver`) through `registry`: `Error(Nil)` for a request that is no tell to
/// a connection (an error line, nothing sent) and for an address no process hosts.
pub fn tell_a_connection(
  registry registry: Registry(Message),
  to to: step.Address,
  request request: Request,
) -> Result(Nil, Nil) {
  case tell_route.told_to_a_connection(to:, request:) {
    Ok(message) -> send_to_a_connection(registry:, to:, message:)
    Error(Nil) -> {
      runtime.log(
        LogError,
        "a rule sent a connection something other than a move told to a unit's address or a chat tell between characters",
        step.no_one,
      )
      Error(Nil)
    }
  }
}

/// How a service reaches the processes its rule names: the same lookups, and
/// a send to a connection, which takes what the service sends to the address `to`
/// wrapped by `wrap` (`SentBySessions`, a map's notice for a unit), and the
/// registration of a unit's address for the connection that hosts it. Only a
/// connection, a zone channel or a unit is sent to; any other address has no process
/// that takes a message from a service. A send `wrap` has no message for is a bug of
/// the sender's rule: an error line, and nothing is sent.
fn connection_reach(
  settings: Settings,
  wrap: fn(step.Address, outgoing) -> Result(Message, Nil),
) -> Reach(outgoing) {
  let registry = settings.registry
  service.Reach(
    locate: locate(settings),
    send: fn(to, outgoing) {
      case wrap(to, outgoing), to {
        Error(Nil), _ -> {
          runtime.log(
            LogError,
            "a service sent a connection something no connection takes",
            step.no_one,
          )
          Error(Nil)
        }
        Ok(message), _ -> send_to_a_connection(registry:, to:, message:)
      }
    },
    start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
    start_unit: fn(_launch) { Error(service.SupervisorNotRunning) },
  )
}

/// Sends the message to the process that hosts the address `to`: the connection's, every
/// member of a zone channel, or the one process of a unit. Any other address has no process
/// that takes a message from a service, and a send to one, like a send to an address nothing
/// hosts, is `Error(Nil)`.
fn send_to_a_connection(
  registry registry: Registry(Message),
  to to: step.Address,
  message message: Message,
) -> Result(Nil, Nil) {
  case to {
    step.Connection(connection:) ->
      registry.deliver(registry, connection, message)
    step.ZoneChannel(..)
    | step.RealmChannel(..)
    | step.GuildChannel(..)
    | step.HomeVisitors(..)
    | step.CustomChannel(..) -> registry.deliver_group(registry, to, message)
    step.Unit(..)
    | step.Sessions
    | step.HandOff
    | step.Store
    | step.Maps
    | step.Map(..)
    | step.Creature(..)
    | step.CharacterNamed(..)
    | step.WhoIndex
    | step.WhoTable
    | step.Groups
    | step.Guilds
    | step.Channels
    | step.Trades -> Error(Nil)
  }
}

/// What a unit takes what a map sends it as: a notice or a relay as the `StaySent` it is
/// (`SentByMap`, `SentByPeer`, `SentByLine`, `SentByPlayer`, `SentByFoe`, `SentByTarget`,
/// `SentByKill`, `SentByPushOff`). Any other outgoing of a map is an answer, a start, the leave's end or a
/// creature's: no send of a unit's mail.
pub fn stay_sent(
  outgoing outgoing: map_message.Outgoing,
) -> Result(StaySent, Nil) {
  case outgoing {
    map_message.Noticed(notice:) -> Ok(SentByMap(notice:))
    map_message.Relayed(delivered:) -> Ok(relayed_sent(delivered:))
    map_message.Joined(..)
    | map_message.Summoned(..)
    | map_message.NotSummoned(..)
    | map_message.NotJoined(..)
    | map_message.Left
    | map_message.StartsUnit(..)
    | map_message.UnitFailedToStart(..)
    | map_message.Seen(..)
    | map_message.Unseen(..)
    | map_message.Retire
    | map_message.Walk(..)
    | map_message.Approached(..)
    | map_message.Withdrew(..)
    | map_message.PlayerDied(..)
    | map_message.CasterGone(..)
    | map_message.Looked(..)
    | map_message.ToldCreature(..)
    | map_message.CopyUse(..)
    | map_message.CopyReset(..) -> Error(Nil)
  }
}

/// What a unit takes what a creature or a player told it through the map as: the news of a unit as
/// `SentByPeer`, a local chat line as `SentByLine`, what another player landed on it as
/// `SentByPlayer`, the creature's threat, release or strike as `SentByFoe`, the answer to its
/// strike as `SentByTarget`, the credit for its death as `SentByKill`, a node it broke as
/// `SentByGather`, and the casts of its that a creature's
/// ledger replaced as `SentByPushOff`.
pub fn relayed_sent(delivered delivered: map_message.Delivered) -> StaySent {
  case delivered {
    map_message.News(news:) -> SentByPeer(news:)
    map_message.Landed(landing:) ->
      SentByPlayer(tell: tell_route.player_tell_of(landing:))
    map_message.Said(said:) -> SentByLine(said:)
    map_message.Tell(payload: map_message.Struck(answered:)) ->
      SentByTarget(answered)
    map_message.Tell(payload: map_message.KillCredit(credit:)) ->
      SentByKill(credit)
    map_message.Tell(payload: map_message.Gathered(gathered:)) ->
      SentByGather(gathered)
    map_message.Tell(payload: map_message.Fight(told:)) -> SentByFoe(told)
    map_message.Tell(payload: map_message.PushedOff(pushed:)) ->
      SentByPushOff(pushed)
  }
}

/// A service under a supervisor of its own, temporary, so one that keeps failing ends it and
/// leaves the server's restart budget alone. The limit is a choice: three in a minute, since
/// each restart loses all the service holds.
fn alone(
  child child: supervision.ChildSpecification(a),
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  supervisor.new(supervisor.OneForOne)
  |> supervisor.restart_tolerance(intensity: 3, period: 60)
  |> supervisor.add(child)
  |> supervisor.supervised
  |> supervision.restart(supervision.Temporary)
}

/// The groups subtree (`alone`): a restart loses every group, and its start has a new number,
/// which the new groups' ids are made from.
pub fn groups(
  settings: Settings,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  alone(
    service_shell.supervised_from(
      name: settings.groups,
      shutdown_ms: settings.groups_shutdown_ms,
      settings: fn() {
        Ok(service_shell.Settings(
          rule: groups_rule.rule(start: runtime.unique_id()),
          reach: connection_reach(settings, fn(_to, addressed) {
            Ok(SentByGroups(addressed:))
          }),
          directory: service.no_asks,
          shutdown_ms: settings.groups_shutdown_ms,
          found_at: None,
          time: settings.service_time,
        ))
      },
    ),
  )
}

/// The trades subtree (`alone`): a restart ends every trade, which the players see.
pub fn trades(
  settings: Settings,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  alone(service_shell.supervised(
    name: settings.trades,
    settings: service_shell.Settings(
      rule: trades_rule.rule(),
      reach: connection_reach(settings, fn(_to, delivery) {
        Ok(SentByTrades(delivery:))
      }),
      directory: service.no_asks,
      shutdown_ms: settings.trades_shutdown_ms,
      found_at: None,
      time: settings.service_time,
    ),
  ))
}

/// The guilds subtree, as the groups': a service that keeps failing ends its own supervisor
/// and leaves the server's restart budget alone. It asks the store through a worker of the
/// ask, which the service ends at the ask's deadline. A worker whose asker died runs on: the
/// database's own limits and the epoch fences protect the data then.
pub fn guilds(
  settings: Settings,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  let store = settings.store
  supervisor.new(supervisor.OneForOne)
  |> supervisor.restart_tolerance(intensity: 3, period: 60)
  |> supervisor.add(service_shell.supervised(
    name: settings.guilds,
    settings: guilds_service.settings(
      limits: settings.guilds_limits,
      reach: connection_reach(settings, fn(_to, addressed) {
        Ok(SentByGuilds(addressed:))
      }),
      directory: fn(request, due, reply) {
        worker.ask(store, request, due, reply)
      },
      shutdown_ms: settings.guilds_shutdown_ms,
      time: settings.service_time,
    ),
  ))
  |> supervisor.supervised
  |> supervision.restart(supervision.Temporary)
}

/// The custom chat channels subtree (`alone`): its service asks the store as the guilds' does.
/// A channel's group takes what the service sends all its members.
pub fn channels(
  settings: Settings,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  let store = settings.store
  alone(service_shell.supervised(
    name: settings.channels,
    settings: channels_service.settings(
      limits: settings.channels_limits,
      reach: connection_reach(settings, fn(_to, addressed) {
        Ok(SentByChannels(addressed:))
      }),
      directory: fn(request, due, reply) {
        worker.ask(store, request, due, reply)
      },
      shutdown_ms: settings.channels_shutdown_ms,
      time: settings.service_time,
    ),
  ))
}

/// The who list's subtree: the table's actor, then the index, under a `rest_for_one` supervisor of
/// their own, a temporary child of the server's. A restart of the index leaves the table and its
/// rows, which the index takes back when it starts; a restart of the table, which loses its rows,
/// restarts the index after it, with none. The supervisor ends when its children fail more than
/// five times in a minute, and the server's tree keeps every other child: a who list is no reason
/// to stop a node, so the supervisor is temporary and is not started again. The limit is a guess:
/// the index has no reason to fail at all, so a repeated failure is a bug that restarting cannot
/// mend, and five in a minute allows a short run of bad luck before it ends.
pub fn who(
  settings: Settings,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  let who = settings.who
  supervisor.new(supervisor.RestForOne)
  |> supervisor.restart_tolerance(intensity: 5, period: 60)
  |> supervisor.add(who_table.supervised(who.table))
  |> supervisor.add(
    service_shell.supervised_from(
      name: who.index,
      shutdown_ms: who.index_shutdown_ms,
      settings: fn() {
        use held <- result.map(who_rows(settings))
        service_shell.Settings(
          rule: who_index.rule(held),
          reach: service.Reach(
            ..service.watch_only(locate: locate(settings)),
            send: fn(to, change) { who_index_sent(who.table, to, change) },
          ),
          directory: service.no_asks,
          shutdown_ms: who.index_shutdown_ms,
          found_at: None,
          time: settings.service_time,
        )
      },
    ),
  )
  |> supervisor.supervised
  |> supervision.restart(supervision.Temporary)
}

/// The rows the table holds, for the index's rule at a start: read once by a call that waits
/// for the writers the table saw to end. A table that is not there or does not answer fails the
/// start, and the supervisor counts a restart.
fn who_rows(
  settings: Settings,
) -> Result(List(who_index.WhoRow(WhoPlayer)), actor.StartError) {
  let who = settings.who
  case who_table.rows(who.table, within_ms: who.rows_call_ms) {
    Ok(held) -> Ok(held)
    Error(who_table.TableNotRunning) ->
      Error(actor.InitFailed("the who table is not running"))
    Error(who_table.NoRowsInTime) ->
      Error(actor.InitFailed("the who table gave no rows in time"))
  }
}

/// What the index sends: a change to the table, by its name, from the index's own process. Any
/// other address has no process that takes a message from the index.
fn who_index_sent(
  table: Name(who_table.Command(WhoPlayer)),
  to: step.Address,
  change: who_index.Outgoing(WhoPlayer),
) -> Result(Nil, Nil) {
  case to {
    step.WhoTable -> who_table.apply(name: table, from: process.self(), change:)
    step.Sessions
    | step.HandOff
    | step.Store
    | step.Maps
    | step.Map(..)
    | step.Connection(..)
    | step.Unit(..)
    | step.Creature(..)
    | step.CharacterNamed(..)
    | step.ZoneChannel(..)
    | step.RealmChannel(..)
    | step.GuildChannel(..)
    | step.HomeVisitors(..)
    | step.CustomChannel(..)
    | step.WhoIndex
    | step.Groups
    | step.Guilds
    | step.Channels
    | step.Trades -> Error(Nil)
  }
}

/// The world subtree: the creature registry, Maps, the creature supervisor, then
/// the map supervisor, under a `rest_for_one` supervisor of their own, a
/// permanent child of the server's.
fn world(
  settings: Settings,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  use tree <- subtree(supervisor.RestForOne)
  let game = settings.game.settings()
  add_world(
    tree:,
    world: settings.world,
    time: settings.service_time,
    realm_id: game.realm_id,
    tables: game.tables,
    reach: connection_reach(settings, fn(_to, _outgoing) { Error(Nil) }),
    unit_settings: unit_settings_of(settings: game),
    players: settings.game.players,
    unit_reach: connection_reach(settings, fn(_to, outgoing) {
      unit_sent_to_a_connection(outgoing:)
    }),
  )
}

/// Adds the creature registry, the unit registry, Maps, the creature supervisor, the map
/// supervisor and the unit supervisor to a `rest_for_one` supervisor, in that order: a
/// registry's restart ends everything after it, Maps' ends the creatures, the maps and the
/// units, and the creature supervisor's and the map supervisor's end the maps and the units, so
/// no map outlives the registries that knew its creatures and units. The unit supervisor comes
/// after the map supervisor so that a stop ends the units first: each unit gives `MapEnded`
/// while its map's run still stands, and no unit has to guess from the map's late end whether
/// the world stopped. A unit is started by the unit supervisor with the rule of its launch, no
/// name, the player's script `players` gives for the launch's ordinal and `unit_reach`, the
/// base reach of what a unit sends the host. The maps and the creatures take their time from
/// `time`.
/// A map is started by the map supervisor with the rule of its id and
/// incarnation, the realm and game tables its players' units are built from, the
/// spawns of its world, no name, and a reach that finds what it watches and
/// sends to its players' connections (`reach`) and to its creatures, and starts
/// them. A creature is started by the creature supervisor with the rule of its
/// spawn, no name, and a reach that sends only its map, through the map's run
/// (`World.map_tells`), and finds the run that started it by that run's pid. The
/// server's tree and the tests start the world with this function. A unit's sends
/// to its host (`ToLink`, `ToCharacter`) go where `unit_reach` sends them; the
/// server's `unit_reach` sends each to a connection (`unit_sent_to_a_connection`).
pub fn add_world(
  tree tree: supervisor.Builder,
  world world: World,
  time time: service_shell.ServiceTime,
  realm_id realm_id: Int,
  tables tables: table_store.Tables,
  reach reach: Reach(map_message.Outgoing),
  unit_settings unit_settings: UnitSettings,
  players players: Players,
  unit_reach unit_reach: Reach(unit_mail.Outgoing),
) -> supervisor.Builder {
  tree
  |> supervisor.add(creature_registry.supervised(world.creatures))
  |> supervisor.add(unit_registry.supervised(world.units))
  |> supervisor.add(world_map_registry.supervised(
    name: world.maps,
    supervisor: world.map_supervisor,
  ))
  |> supervisor.add(
    creature_supervisor.supervisor(
      name: world.creature_supervisor,
      shutdown_ms: world.creature_shutdown_ms,
      start: fn(start: creature_supervisor.CreatureProcessStart) {
        start_creature_process(world:, time:, reach:, start:)
      },
    ),
  )
  |> supervisor.add(
    world_map_registry.map_supervisor(
      name: world.map_supervisor,
      shutdown_ms: world.map_shutdown_ms,
      start: fn(start: world_map_registry.MapStart) {
        service_shell.start_unnamed(service_shell.Settings(
          rule: map.rule(
            map: start.map,
            incarnation: start.incarnation,
            realm_id:,
            tables:,
            spawns: content_spawn.world(world.spawns, start.map.world_id),
            summons: content_spawn.summon_checks(world.spawns),
            kinds: content_creature_kind.kinds(world.spawns),
            numbers: content_game_number.numbers(world.spawns),
            idle_stop_ms: world.idle_stop_ms,
            sweep_ms: world.sweep_ms,
            creature_sets: content_creature_set.sets(world.spawns),
            event_records: content_public_event.records(world.spawns),
          ),
          reach: map_reach(world:, reach:),
          directory: service.no_asks,
          shutdown_ms: world.map_shutdown_ms,
          found_at: Some(service_shell.ToldThrough(scope: world.map_tells)),
          time:,
        ))
      },
    ),
  )
  |> supervisor.add(
    unit_supervisor.supervisor(
      name: world.unit_supervisor,
      shutdown_ms: world.unit_shutdown_ms,
      start: fn(start: unit_supervisor.UnitProcessStart) {
        start_unit_process(
          world:,
          unit_settings:,
          players:,
          reach: unit_reach,
          start:,
        )
      },
    ),
  )
}

/// The registry a reach finds in itself, before it asks its base.
type Registered {
  Creatures
  Units
}

/// How a map, a creature or a unit finds the process an address names: the run of the map
/// that started it by that run's pid (`own_run`: map, incarnation and pid), since Maps is
/// waiting on the run's start while the run starts its creatures and units, an address of
/// a kind of registry it has (`kinds`) through that registry, and any other through `base`. A
/// map has both, since it watches the unit of each join as it watches a creature.
fn reach_locate(
  world world: World,
  kinds kinds: List(Registered),
  own_run own_run: Option(#(MapId, Int, Pid)),
  base base: Locate,
) -> Locate {
  let finds_creatures = list.contains(kinds, Creatures)
  let finds_units = list.contains(kinds, Units)
  fn(address) {
    case address, own_run {
      step.Map(map:, incarnation:), Some(#(own_map, own_incarnation, run))
        if map == own_map && incarnation == own_incarnation
      -> Ok(run)
      step.Creature(map:, incarnation:, unit_id:, life:), _ if finds_creatures ->
        creature_registry.find(
          world.creatures,
          map:,
          incarnation:,
          unit_id:,
          life:,
        )
      step.Unit(address:), _ if finds_units ->
        unit_registry.find(world.units, address)
      step.Sessions, _
      | step.HandOff, _
      | step.Store, _
      | step.Maps, _
      | step.Map(..), _
      | step.Connection(..), _
      | step.Creature(..), _
      | step.Unit(..), _
      | step.CharacterNamed(..), _
      | step.ZoneChannel(..), _
      | step.RealmChannel(..), _
      | step.GuildChannel(..), _
      | step.HomeVisitors(..), _
      | step.CustomChannel(..), _
      | step.WhoIndex, _
      | step.WhoTable, _
      | step.Groups, _
      | step.Guilds, _
      | step.Channels, _
      | step.Trades, _
      -> base(address)
    }
  }
}

/// A map's reach: the given one for everything but its creatures and its units. A creature is
/// found and sent each `Outgoing` through the creature registry as the creature's message
/// (`creature.told_by_map`), the tells of players among them, and started under the creature
/// supervisor; the creature registry is told here and nowhere else: a creature hears about a
/// player from its map alone. A unit is found for the map's watch of it, and sent the notices and
/// relays, through the unit registry
/// (`unit_told_by_map`) and started under the unit supervisor. `world.maps_reach` wraps the
/// reach as it stands for everything but the creatures' tells, so a test or a load tool can hold
/// a unit's news back or stand in for a unit.
fn map_reach(
  world world: World,
  reach reach: Reach(map_message.Outgoing),
) -> Reach(map_message.Outgoing) {
  let hooked =
    world.maps_reach(
      service.Reach(
        locate: reach.locate,
        send: fn(to, outgoing) {
          case to {
            step.Unit(address:) ->
              unit_told_by_map(units: world.units, address:, outgoing:)
            step.Creature(..)
            | step.Sessions
            | step.HandOff
            | step.Store
            | step.Maps
            | step.Map(..)
            | step.Connection(..)
            | step.CharacterNamed(..)
            | step.ZoneChannel(..)
            | step.RealmChannel(..)
            | step.GuildChannel(..)
            | step.HomeVisitors(..)
            | step.CustomChannel(..)
            | step.WhoIndex
            | step.WhoTable
            | step.Groups
            | step.Guilds
            | step.Channels
            | step.Trades -> reach.send(to, outgoing)
          }
        },
        start_creature: fn(creature) {
          creature_supervisor.start_creature(
            supervisor: world.creature_supervisor,
            creature:,
          )
        },
        start_unit: fn(outgoing) {
          case unit_launch(outgoing:) {
            Ok(launch) ->
              unit_supervisor.start_unit(
                supervisor: world.unit_supervisor,
                launch:,
              )
            Error(Nil) -> Error(service.SupervisorNotRunning)
          }
        },
      ),
    )
  service.Reach(
    locate: reach_locate(
      world:,
      kinds: [Creatures, Units],
      own_run: None,
      base: hooked.locate,
    ),
    send: fn(to, outgoing) {
      case to {
        step.Creature(map:, incarnation:, unit_id:, life:) ->
          creature.told_by_map(outgoing)
          |> result.try(fn(message) {
            creature_registry.tell(
              world.creatures,
              map:,
              incarnation:,
              unit_id:,
              life:,
              message:,
            )
          })
        step.Unit(..)
        | step.Sessions
        | step.HandOff
        | step.Store
        | step.Maps
        | step.Map(..)
        | step.Connection(..)
        | step.CharacterNamed(..)
        | step.ZoneChannel(..)
        | step.RealmChannel(..)
        | step.GuildChannel(..)
        | step.HomeVisitors(..)
        | step.CustomChannel(..)
        | step.WhoIndex
        | step.WhoTable
        | step.Groups
        | step.Guilds
        | step.Channels
        | step.Trades -> hooked.send(to, outgoing)
      }
    },
    start_creature: hooked.start_creature,
    start_unit: hooked.start_unit,
  )
}

/// The launch a map's `StartsUnit` carries, or `Error(Nil)` for any other outgoing, which starts
/// nothing.
pub fn unit_launch(
  outgoing outgoing: map_message.Outgoing,
) -> Result(start.UnitLaunch, Nil) {
  case outgoing {
    map_message.StartsUnit(launch:) -> Ok(launch)
    map_message.Joined(..)
    | map_message.NotJoined(..)
    | map_message.UnitFailedToStart(..)
    | map_message.Summoned(..)
    | map_message.NotSummoned(..)
    | map_message.Left
    | map_message.Noticed(..)
    | map_message.Relayed(..)
    | map_message.Seen(..)
    | map_message.Unseen(..)
    | map_message.Retire
    | map_message.Walk(..)
    | map_message.Approached(..)
    | map_message.Withdrew(..)
    | map_message.PlayerDied(..)
    | map_message.CasterGone(..)
    | map_message.Looked(..)
    | map_message.ToldCreature(..)
    | map_message.CopyUse(..)
    | map_message.CopyReset(..) -> Error(Nil)
  }
}

/// What the map sends the unit at `address`, as the unit's mail: its notices and relays as the
/// `StaySent` they are, and `Left` as the notice that the unit was taken out (`TakenOut`). Any
/// other outgoing is no send to a unit, and a unit that is not running drops the message.
pub fn unit_told_by_map(
  units units: UnitRegistry,
  address address: UnitAddress,
  outgoing outgoing: map_message.Outgoing,
) -> Result(Nil, Nil) {
  case outgoing, stay_sent(outgoing:) {
    map_message.Left, _ ->
      unit_registry.tell(units, address, unit_mail.TakenOut)
    _, Ok(sent) -> unit_registry.tell(units, address, unit_mail.StaySent(sent:))
    _, Error(Nil) -> Error(Nil)
  }
}

/// What a connection takes what a unit sends it as: the link's mail and the character's message,
/// each with the time of the input the unit was taking. A send to the map's run or a viewer's
/// unit is no send to a connection.
fn unit_sent_to_a_connection(
  outgoing outgoing: unit_mail.Outgoing,
) -> Result(Message, Nil) {
  case outgoing {
    unit_mail.ToLink(stamp:, mail:) -> Ok(SentToLink(stamp:, mail:))
    unit_mail.ToCharacter(stamp:, from:, message:) ->
      Ok(SentToCharacter(stamp:, from:, message:))
    unit_mail.ToMap(..) | unit_mail.ToUnit(..) -> Error(Nil)
  }
}

/// Starts one unit as the unit supervisor asks (genesis_prime/unit/supervisor `start_process`): the
/// unit's settings from the launch, a fault of the tables a failed start, and the shell of the
/// unit's rule, which joins the unit's address in the registry as it starts. The unit takes
/// its time from the script of its player's connection, which `players` gives for the launch's
/// ordinal.
fn start_unit_process(
  world world: World,
  unit_settings unit_settings: UnitSettings,
  players players: Players,
  reach reach: Reach(unit_mail.Outgoing),
  start start: unit_supervisor.UnitProcessStart,
) -> actor.StartResult(Subject(Call(unit_mail.Mail, unit_mail.Outgoing))) {
  unit_supervisor.start_process(
    start:,
    registry: world.units,
    unit_settings:,
    entry_deadline_ms: world.unit_entry_deadline_ms,
    shutdown_ms: world.unit_shutdown_ms,
    players:,
    reach: unit_reach(world:, reach:, start:),
  )
}

/// What a viewer's move is to the unit at `address`: its mail as the `StaySent(SentByMove)` it
/// is, unstamped, so the unit's shell writes a line for it. A unit that is not running drops it.
pub fn unit_told_by_move(
  units units: UnitRegistry,
  address address: UnitAddress,
  move move: move_stamp.Move,
) -> Result(Nil, Nil) {
  unit_registry.tell(
    units,
    address,
    unit_mail.StaySent(exchange.SentByMove(move:)),
  )
}

/// A unit's reach: the base reach's send to the host's connection (`Connection(link)`: its
/// tells for the link and the character), the run of the unit's map by the pid the unit was
/// started with, a send to it by the way a creature's tells go (`ToMap`, as the map's scope
/// takes a tell), and a viewer's unit through the unit registry (`ToUnit`, as the viewer's
/// `StaySent(SentByMove)`).
fn unit_reach(
  world world: World,
  reach reach: Reach(unit_mail.Outgoing),
  start start: unit_supervisor.UnitProcessStart,
) -> Reach(unit_mail.Outgoing) {
  let own = start.launch.placement
  service.Reach(
    ..reach,
    locate: reach_locate(
      world:,
      kinds: [Units],
      own_run: Some(#(own.map, own.incarnation, start.run)),
      base: reach.locate,
    ),
    send: fn(to, outgoing) {
      case outgoing, to {
        unit_mail.ToUnit(move:), step.Unit(address:) ->
          unit_told_by_move(units: world.units, address:, move:)
        unit_mail.ToMap(told:), step.Map(..) -> {
          group_registry.deliver_to(
            start.run,
            TellCall(message: map_message.Tells(told:)),
          )
          Ok(Nil)
        }
        unit_mail.ToLink(..), step.Connection(..)
        | unit_mail.ToCharacter(..), step.Connection(..)
        -> reach.send(to, outgoing)
        unit_mail.ToUnit(..), _
        | unit_mail.ToMap(..), _
        | unit_mail.ToLink(..), _
        | unit_mail.ToCharacter(..), _
        -> Error(Nil)
      }
    },
  )
}

/// Starts one creature as the creature supervisor asks: the shell of its rule,
/// which joins the creature's address in the registry as it starts.
fn start_creature_process(
  world world: World,
  time time: service_shell.ServiceTime,
  reach reach: Reach(map_message.Outgoing),
  start start: creature_supervisor.CreatureProcessStart,
) -> actor.StartResult(Subject(Call(creature.Message, creature.Outgoing))) {
  let wanted = start.creature
  case spawn_of_start(world:, wanted:) {
    Error(Nil) ->
      Error(actor.InitFailed(
        "the creature names a spawn the world does not hold",
      ))
    Ok(found) ->
      service_shell.start_unnamed(service_shell.Settings(
        rule: creature.rule(
          creature: wanted,
          spawn: found,
          kind: harvest_node.kind_of_life(
            unit_type: found.unit_type,
            kind: creature_kind.kind_of(
              kinds: content_creature_kind.kinds(world.spawns),
              creature2_id: { found.creature_id }.value,
            ),
            // Each life of a node draws its own time away.
            draw: int.random(harvest_node.return_spread_ms + 1),
          ),
          numbers: content_game_number.numbers(world.spawns),
          route: route_of_start(world:, wanted:),
          ground: ground_of_start(world:, wanted:),
        ),
        reach: creature_reach(world:, reach:, start:),
        directory: service.no_asks,
        shutdown_ms: world.creature_shutdown_ms,
        found_at: Some(service_shell.FoundAt(
          scope: creature_registry.scope(world.creatures),
          address: step.Creature(
            map: wanted.map,
            incarnation: wanted.incarnation,
            unit_id: wanted.unit_id,
            life: wanted.life,
          ),
        )),
        time:,
      ))
  }
}

/// The spawn a creature is started at: a stored one is read from its world's
/// term, and a run-only one is built again from the summon the map checked, with
/// the world's summon checks, so the map and the creature hold the same spawn
/// (genesis_prime/platform/address/spawn_source). `Error(Nil)` for a stored id the
/// world does not hold.
fn spawn_of_start(
  world world: World,
  wanted wanted: step.CreatureStart,
) -> Result(creature_spawn.Spawn, Nil) {
  case wanted.spawn {
    spawn_source.Stored(id:) ->
      content_spawn.world(world.spawns, wanted.map.world_id).by_id
      |> dict.get(id)
    spawn_source.RunOnly(summoned:) -> {
      let assert Ok(built) =
        spawn.summoned(
          checks: content_spawn.summon_checks(world.spawns),
          summoned:,
        )
        as "the map checked this summon with the same checks, so the creature's start finds no refusal"
      Ok(built)
    }
  }
}

/// The route a creature walks: the one its stored spawn has in the route book the load put, none for a
/// run-only spawn (a development command's) or a spawn with no route.
fn route_of_start(
  world world: World,
  wanted wanted: step.CreatureStart,
) -> Option(creature_route_book.RouteKey) {
  case wanted.spawn {
    spawn_source.Stored(id: spawn_id.SpawnId(id)) ->
      creature_route_book.key_of(content: world.spawns, spawn_id: id)
    spawn_source.RunOnly(..) -> None
  }
}

/// The ground a creature walks on: its world's, as the load put it, for a stored spawn; none for a
/// run-only spawn (a development command's), which walks straight lines.
fn ground_of_start(
  world world: World,
  wanted wanted: step.CreatureStart,
) -> Option(terrain.Ground) {
  case wanted.spawn {
    spawn_source.Stored(..) ->
      Some(content_terrain.world(
        key: world.spawns,
        world_id: wanted.map.world_id,
      ))
    spawn_source.RunOnly(..) -> None
  }
}

/// A creature's reach: it finds the run that started it by that run's pid, since
/// Maps is waiting on the run's start while the run starts its creatures, finds
/// any other process as the world's reach does, and sends its map, through the run's
/// pid, what a player is to hear of its unit (genesis_prime/map/map): it sends
/// no connection.
fn creature_reach(
  world world: World,
  reach reach: Reach(map_message.Outgoing),
  start start: creature_supervisor.CreatureProcessStart,
) -> Reach(creature.Outgoing) {
  let own = start.creature
  service.Reach(
    locate: reach_locate(
      world:,
      kinds: [Creatures],
      own_run: Some(#(own.map, own.incarnation, start.run)),
      base: reach.locate,
    ),
    send: fn(to, news) {
      case to {
        step.Map(map:, incarnation:)
          if map == own.map && incarnation == own.incarnation
        ->
          Ok(group_registry.deliver_to(
            pid: start.run,
            message: TellCall(
              message: map_message.Tells(told: creature.told_to_map(
                outgoing: news,
              )),
            ),
          ))
        step.Sessions
        | step.HandOff
        | step.Store
        | step.Maps
        | step.Map(..)
        | step.Connection(..)
        | step.Unit(..)
        | step.Creature(..)
        | step.CharacterNamed(..)
        | step.ZoneChannel(..)
        | step.RealmChannel(..)
        | step.GuildChannel(..)
        | step.HomeVisitors(..)
        | step.CustomChannel(..)
        | step.WhoIndex
        | step.WhoTable
        | step.Groups
        | step.Guilds
        | step.Channels
        | step.Trades -> Error(Nil)
      }
    },
    start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
    start_unit: fn(_launch) { Error(service.SupervisorNotRunning) },
  )
}

/// The login subtree: the STS listener, then the auth listener, under a
/// supervisor of their own, a permanent child of the server's.
fn login(
  settings: Settings,
  directory: Directory,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  use tree <- subtree(supervisor.OneForOne)
  tree
  |> serve(
    settings:,
    served: settings.login.sts,
    rule: sts_connection.rule,
    directory:,
    registry: None,
    stamped: not_stamped,
    recorded: not_recorded,
  )
  |> serve(
    settings:,
    served: settings.login.auth,
    rule: auth_connection.rule,
    directory:,
    registry: None,
    stamped: not_stamped,
    recorded: not_recorded,
  )
}

/// The login's connections take no message from a player's other shell.
fn not_stamped(_message: message) -> Option(Now) {
  None
}

/// The login's connections start no shell of their player's, so no request carries a writer.
fn not_recorded(request: request, _writer: Writer) -> request {
  request
}

/// The join a game connection asks of a map, with the connection's writer put in, so the unit the
/// map starts for the join writes its inputs through it; any other request as it is.
fn recorded_join(request request: Request, writer writer: Writer) -> Request {
  case tell_route.kind_of(request:) {
    tell_route.MapJoinKind(map:, join: map_message.Join(..) as join) ->
      AskGame(AskMap(
        map:,
        message: map_message.Join(..join, writer: Some(writer)),
      ))
    tell_route.MapJoinKind(..)
    | tell_route.ChatTellKind(..)
    | tell_route.FriendTellKind(..)
    | tell_route.GroupPeerTellKind(..)
    | tell_route.GuildPeerTellKind(..)
    | tell_route.GroupsTellKind(..)
    | tell_route.GuildsTellKind(..)
    | tell_route.ChannelsTellKind(..)
    | tell_route.TradesTellKind(..)
    | tell_route.TraderTellKind(..)
    | tell_route.UnitTellKind(..)
    | tell_route.WhoIndexTellKind(..)
    | tell_route.WhoReadKind(..)
    | tell_route.OtherKind -> request
  }
}

/// The time a message to a game connection carries when its player's unit sent it: the
/// connection takes it as an input the unit's step caused (genesis_prime/platform/socket/script
/// `caused`).
fn stamped_by_the_unit(message message: Message) -> Option(Now) {
  case message {
    SentToLink(stamp:, ..) | SentToCharacter(stamp:, ..) -> Some(stamp)
    SentBySessions(..)
    | SentByChat(..)
    | SentByFriend(..)
    | SentByGroups(..)
    | SentByGuilds(..)
    | SentByChannels(..)
    | SentByGroupPeer(..)
    | SentByGuildPeer(..)
    | SentByTrades(..)
    | SentByWho(..) -> None
  }
}

/// The game subtree: the registry and the game listener, in that order, under
/// a `rest_for_one` supervisor of their own, a permanent child of the
/// server's. The registry's restart restarts the listener, since a restarted
/// registry knows no connection.
fn game(
  settings: Settings,
  directory: Directory,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  use tree <- subtree(supervisor.RestForOne)
  tree
  |> supervisor.add(registry.supervised(settings.registry))
  |> serve(
    settings:,
    served: settings.game,
    rule: game_connection.rule,
    directory:,
    registry: Some(settings.registry),
    stamped: stamped_by_the_unit,
    recorded: recorded_join,
  )
}

/// A subtree of the server's tree: a supervisor of its own with the given
/// strategy that restarts three times in ten seconds, the limit of every
/// subtree. With `OneForOne` a fault in one child leaves the others as they
/// are; with `RestForOne` it also restarts the children added after it. `add`
/// puts the subtree's children on it.
fn subtree(
  strategy: supervisor.Strategy,
  add: fn(supervisor.Builder) -> supervisor.Builder,
) -> supervision.ChildSpecification(supervisor.Supervisor) {
  supervisor.new(strategy)
  |> supervisor.restart_tolerance(intensity: 3, period: 10)
  |> add
  |> supervisor.supervised
}

/// Adds one listener, whose connections run the rule `rule` makes from the
/// listener's own settings, with the send and shutdown deadlines every
/// listener shares. Its connections join `registry` when there is one, so a
/// rule can be sent to and watched by its connection's id.
fn serve(
  tree: supervisor.Builder,
  settings settings: Settings,
  served served: Served(rule_settings),
  rule rule: fn(rule_settings) ->
    ConnectionRule(rule_settings, state, Request, message, Answer),
  directory directory: Directory,
  registry registry: Option(Registry(message)),
  stamped stamped: fn(message) -> Option(Now),
  recorded recorded: fn(Request, Writer) -> Request,
) -> supervisor.Builder {
  supervisor.add(
    tree,
    listener.supervised(Listener(
      name: served.listener,
      port: served.port,
      max_connections: served.max_connections,
      connection: connection_shell.Settings(
        rule: rule(served.settings),
        send_deadline_ms: settings.send_deadline_ms,
        shutdown_ms: settings.connection_shutdown_ms,
        wire_recorder: option.map(served.wire_recorder, fn(recorder) {
          writer.Records(
            recorder:,
            writers: settings.writers,
            answer_ms: settings.writer_answer_ms,
          )
        }),
        scripts: served.scripts,
        directory:,
        registry:,
        locate: connection_locate(settings),
        deliver: connection_deliver(settings),
        stamped:,
        recorded:,
      ),
    )),
  )
}

/// What the unit's rules read of the game's settings, which a unit that is a process of its own
/// is started with.
pub fn unit_settings_of(
  settings settings: connection_state.Settings,
) -> UnitSettings {
  UnitSettings(
    tables: settings.tables,
    zone_welcomes: settings.zone_welcomes,
    projector_landings: settings.projector_landings,
    cave_pads: settings.cave_pads,
    plot_arrival: skyplot_property.skyplot(tables: settings.tables).entry,
    server_proxies: settings.server_proxies,
    visibility: settings.visibility,
    ask_deadline_ms: settings.ask_deadline_ms,
    numbers: settings.numbers,
    class_resources: settings.class_resources,
    camp_countdown_ms: settings.game.camp_countdown_ms,
    use_targets: fn(view) {
      objective.use_targets(
        view:,
        tables: settings.tables,
        scripts: settings.script_rows,
      )
    },
  )
}
