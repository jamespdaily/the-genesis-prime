//// The load run: finds how many players the server keeps up with on the real
//// protocol path, and what breaks first.
////
//// ```
//// gleam run -m load/load_run
//// ```
////
//// The environment is the server's own (`genesis_prime`): PGHOST, PGPORT,
//// PGUSER, PGPASSWORD and PGDATABASE name a migrated database that is empty of
//// accounts (the run seeds `load-0`, `load-1`, ...), GENESIS_TABLE_DIR the
//// client's tables, GENESIS_GAME_ADDRESS (127.0.0.1) and GENESIS_REALM_NAME. The
//// server's ports are the client's defaults, so no server may be running. Both
//// ramps use the one database, so the accounts of the second follow the first's.
////
//// ```
////  this node (the load clients, 4 schedulers)        peer node (the server, all cores)
////   players: login, create, enter, ping  ── TCP ──▶   STS, auth and game listeners
////   one sample a second  ◀── peer call ──────────     load/load_sample
//// ```
////
//// A ramp starts the server in a node of its own with every listener's cap
//// raised, so no cap is what the run finds, and then goes through steps of
//// 50, 100, 200 ... up to 12,800 players. A step seeds a fresh account for each
//// player, has the players arrive evenly over 10 s (or at 500 a second, when
//// that is longer: this Mac's accept queue overflowed at 4,000 connects at
//// once), hold for 30 s, pinging, and leave. It is sampled until the server
//// holds no connection, or for a minute, so what the leaving does is judged
//// too; the run then waits for the closed sockets to leave TIME_WAIT. A step is
//// judged by `load/load_step`: kept, failed (on which lines), or
//// limited by the clients. The first step that is not kept is followed by one
//// step halfway back to the last that was, rounded to 50, and the ramp ends.
//// Its maximum is the most players of any step that was kept. The run makes two
//// ramps, each on a server of its own, and reports the lower maximum.
////
//// The clients share the machine with the server: macOS cannot pin cores, so
//// the clients' node is limited to four schedulers and each step reports how
//// much of them the clients used. Each player holds three sockets from this
//// machine's 16,384 local ports (49152 to 65535), so the ports are the clients'
//// limit at about 5,400 players, and a player that finds none (`eaddrnotavail`)
//// makes its step clients-limited.

import bots/login_client.{type Ports, Ports}
import genesis_prime
import genesis_prime/connection/state as connection_state
import genesis_prime/platform/game_settings.{type GameSettings}
import genesis_prime/platform/health/health
import genesis_prime/platform/readiness
import genesis_prime/platform/socket/listener
import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/worker
import genesis_prime/root/application
import genesis_prime/root/server.{type Settings}
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Pid}
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import load/load_player.{type Account, type Report, type Stage, type Walked}
import load/load_sample.{type Sample}
import load/load_step.{type Observation, type Verdict, Kept, Observation}
import load/load_wait_lock
import pog
import simplifile

/// A player that did not finish its path: the stage it was at, or none when it
/// failed while pinging, and what stopped it.
pub type Failure {
  Failure(player: Int, at: Option(Stage), reason: String)
}

/// What one step of players showed.
pub type Outcome {
  Outcome(
    observation: Observation,
    failures: List(Failure),
    /// For each player that finished its path, its stages in order, each with
    /// the milliseconds it took.
    stage_times: List(List(#(Stage, Int))),
    /// For each walking player that finished, what it sent and read.
    walked: List(Walked),
  )
}

/// What a step's collector hears.
type Heard {
  Told(Report)
  Ended(process.Down)
}

/// Where a step's collector is: hearing players that are still playing, or,
/// once every player has ended, waiting until `until_ms` on the monotonic
/// clock for the server's connections to close.
type Phase {
  Playing
  Draining(until_ms: Int)
}

/// A step's collector: what the players have told it and what it has sampled.
/// `players` holds those that have not ended.
type Collecting {
  Collecting(
    selector: process.Selector(Heard),
    players: Dict(Pid, Int),
    reached: Dict(Int, List(#(Stage, Int))),
    trips: List(List(Int)),
    walked: List(Walked),
    lag_ms: Int,
    failures: List(Failure),
    unconnected: Int,
    server: List(Sample),
    clients: List(Sample),
    next_sample_ms: Int,
    arrived_ms: Int,
    held_ms: Int,
    phase: Phase,
    sample_server: fn() -> Sample,
  )
}

/// How many connections each listener may hold during the run: more than the
/// run reaches.
const cap_for_the_run = 1_000_000

const first_players = 50

const most_players = 12_800

/// The most players that begin in a second: this Mac's accept queue overflowed
/// when 4,000 connects came at once and held at 500 a second.
const arrivals_per_second = 500

const hold_ms = 30_000

/// How often the nodes are sampled, in milliseconds.
const sample_every_ms = 1000

/// How long a step waits for the server's connections to close after its
/// players ended, in milliseconds.
const drain_ms = 60_000

/// How long the run waits after a step for the closed sockets to leave
/// TIME_WAIT, which holds each one's local port for twice this machine's maximum
/// segment lifetime (`sysctl net.inet.tcp.msl`, 15 s), in milliseconds. Left
/// held, they take the ports the next step's players connect from.
const settle_ms = 35_000

/// How many schedulers the clients' node has.
const client_schedulers = 4

/// Plays one step on the server at `ports`: a player for each account, arriving
/// evenly over `arrival_ms`, pinging until `hold_ms` after the last arrives.
/// `sample_server` reads the server once a second; the clients' own node is
/// read here. The samples go on after the players leave, until the server holds
/// no connection or a minute has passed. Gives what the players and the samples
/// showed.
fn run_step(
  ports ports: Ports,
  accounts accounts: List(Account),
  arrival_ms arrival_ms: Int,
  hold_ms hold_ms: Int,
  sample_server sample_server: fn() -> Sample,
) -> Outcome {
  run_step_walking(
    ports:,
    accounts:,
    arrival_ms:,
    hold_ms:,
    walking: False,
    presses_at_ms: [],
    reading: load_player.DropFrames,
    sample_server:,
  )
}

/// `run_step` with the players walking as well when `walking` is true: each
/// sends a movement message every 125 ms until the step ends
/// (`load/load_player`) and presses its ability at each of `presses_at_ms`,
/// in milliseconds on the monotonic clock; each player opens the frames it is written when
/// `reading` says so, and the outcome holds what each read of the others.
pub fn run_step_walking(
  ports ports: Ports,
  accounts accounts: List(Account),
  arrival_ms arrival_ms: Int,
  hold_ms hold_ms: Int,
  walking walking: Bool,
  presses_at_ms presses_at_ms: List(Int),
  reading reading: load_player.Reading,
  sample_server sample_server: fn() -> Sample,
) -> Outcome {
  let report = process.new_subject()
  let count = list.length(accounts)
  let started_ms = runtime.now().monotonic_ms
  let held_ms = started_ms + arrival_ms + hold_ms
  let players =
    list.index_map(accounts, fn(account, player) {
      let pid =
        process.spawn_unlinked(fn() {
          load_player.play(
            player:,
            account:,
            ports:,
            begin_at_ms: started_ms + player * arrival_ms / int.max(count, 1),
            until_ms: held_ms,
            walking:,
            presses_at_ms:,
            reading:,
            report:,
          )
        })
      let _monitor = process.monitor(pid)
      #(pid, player)
    })
  Collecting(
    selector: process.new_selector()
      |> process.select_map(report, Told)
      |> process.select_monitors(Ended),
    players: dict.from_list(players),
    reached: dict.new(),
    trips: [],
    walked: [],
    lag_ms: 0,
    failures: [],
    unconnected: 0,
    server: [],
    clients: [],
    next_sample_ms: started_ms,
    arrived_ms: started_ms + arrival_ms,
    held_ms:,
    phase: Playing,
    sample_server:,
  )
  |> collect
  |> outcome
}

/// Hears the players and samples the nodes until every player has ended and the
/// server holds no connection, or the wait for that is over.
fn collect(collecting: Collecting) -> Collecting {
  let now = runtime.now().monotonic_ms
  let collecting = case collecting.phase, dict.is_empty(collecting.players) {
    Playing, True ->
      sample(
        Collecting(..collecting, phase: Draining(until_ms: now + drain_ms)),
      )
    Playing, False | Draining(..), _ if now >= collecting.next_sample_ms ->
      sample(collecting)
    Playing, False | Draining(..), _ -> collecting
  }
  let drained =
    list.first(collecting.server)
    |> result.map(fn(last) { int.sum(load_sample.connections(last)) == 0 })
    |> result.unwrap(True)
  case collecting.phase {
    Draining(until_ms:) if drained || now >= until_ms -> collecting
    Playing | Draining(..) -> {
      let wait = int.max(1, collecting.next_sample_ms - now)
      case process.selector_receive(from: collecting.selector, within: wait) {
        Ok(heard) -> collect(hear(collecting, heard))
        Error(Nil) -> collect(collecting)
      }
    }
  }
}

/// Reads both nodes, the newest sample first.
fn sample(collecting: Collecting) -> Collecting {
  Collecting(
    ..collecting,
    server: [collecting.sample_server(), ..collecting.server],
    clients: [load_sample.take_node(), ..collecting.clients],
    next_sample_ms: collecting.next_sample_ms + sample_every_ms,
  )
}

fn hear(collecting: Collecting, heard: Heard) -> Collecting {
  case heard {
    Told(load_player.Begun(lag_ms:, ..)) ->
      Collecting(..collecting, lag_ms: int.max(collecting.lag_ms, lag_ms))
    Told(load_player.Reached(player:, stage:, took_ms:)) ->
      Collecting(
        ..collecting,
        reached: dict.upsert(collecting.reached, player, fn(stages) {
          [#(stage, took_ms), ..option.unwrap(stages, [])]
        }),
      )
    Told(load_player.Finished(round_trips_us:, walked:, ..)) ->
      Collecting(
        ..collecting,
        trips: [round_trips_us, ..collecting.trips],
        walked: [walked, ..collecting.walked],
      )
    Ended(process.ProcessDown(pid:, reason:, ..)) -> {
      let ended =
        Collecting(..collecting, players: dict.delete(collecting.players, pid))
      case reason, dict.get(collecting.players, pid) {
        process.Normal, _ -> ended
        _, Ok(player) -> failed(collecting: ended, player:, reason:)
        _, Error(Nil) -> panic as "a player that ended was one the step started"
      }
    }
    Ended(process.PortDown(..)) -> collecting
  }
}

/// Counts a player's end as the machine's, when it found no local port to
/// connect from, or else as a failure at the stage after the last it reported.
fn failed(
  collecting collecting: Collecting,
  player player: Int,
  reason reason: process.ExitReason,
) -> Collecting {
  case no_local_port(reason) {
    True -> Collecting(..collecting, unconnected: collecting.unconnected + 1)
    False -> {
      let done = list.length(reached_of(collecting, player))
      Collecting(..collecting, failures: [
        Failure(
          player:,
          at: list.drop(load_player.stages(), done)
            |> list.first
            |> option.from_result,
          reason: describe_exit(reason),
        ),
        ..collecting.failures
      ])
    }
  }
}

fn reached_of(collecting: Collecting, player: Int) -> List(#(Stage, Int)) {
  dict.get(collecting.reached, player)
  |> result.map(list.reverse)
  |> result.unwrap([])
}

fn outcome(collecting: Collecting) -> Outcome {
  let finished =
    list.filter_map(dict.keys(collecting.reached), fn(player) {
      let stages = reached_of(collecting, player)
      case list.length(stages) == list.length(load_player.stages()) {
        True -> Ok(stages)
        False -> Error(Nil)
      }
    })
  Outcome(
    observation: Observation(
      failures: list.length(collecting.failures),
      login_to_world_ms: list.map(finished, fn(stages) {
        list.take(stages, 6) |> list.map(fn(stage) { stage.1 }) |> int.sum
      }),
      ping_round_trip_us: list.flatten(collecting.trips),
      server: list.reverse(collecting.server),
      clients: list.reverse(collecting.clients),
      unconnected: collecting.unconnected,
      start_lag_ms: collecting.lag_ms,
      arrived_ms: collecting.arrived_ms,
      held_ms: collecting.held_ms,
    ),
    failures: list.sort(collecting.failures, fn(first, second) {
      int.compare(first.player, second.player)
    }),
    stage_times: finished,
    walked: collecting.walked,
  )
}

/// The ramp's next step, from the steps so far in order: the first doubles from
/// 50 players to 12,800; the first that is not kept is followed by one halfway
/// back to the last that was, rounded to 50, and then none.
fn next_players(history: List(#(Int, Verdict))) -> Option(Int) {
  case list.reverse(history) {
    [] -> Some(first_players)
    [#(players, verdict), ..earlier] ->
      case verdict == Kept, list.any(earlier, fn(step) { step.1 != Kept }) {
        True, False if players * 2 <= most_players -> Some(players * 2)
        False, False -> {
          let middle = { maximum(history) + players } / 2 / 50 * 50
          case middle > maximum(history) && middle < players {
            True -> Some(middle)
            False -> None
          }
        }
        _, _ -> None
      }
  }
}

/// The most players of any step that was kept, 0 when none was.
fn maximum(history: List(#(Int, Verdict))) -> Int {
  history
  |> list.filter(fn(step) { step.1 == Kept })
  |> list.fold(0, fn(most, step) { int.max(most, step.0) })
}

/// Runs in the server's node: starts the server's tree as `gleam run` does, on
/// the database the environment names, with every listener's cap raised for the
/// run, waits until the database answers and its migrations are the files', and
/// gives the settings it started with.
fn start_server() -> Settings {
  start_server_with(change: fn(settings) { settings })
}

/// `start_server` with the settings changed by `change` before the tree starts,
/// for a run that must not take the client's default ports.
pub fn start_server_with(change change: fn(Settings) -> Settings) -> Settings {
  start_server_sampling(sampling: True, change:)
}

/// `start_server_with`, with the harness's own sampler started in the node only when `sampling`
/// is true: it switches the schedulers' wall time on and keeps it on
/// (`load_sample_ffi:start`), so a run that must have the flag off, or that has the server's own
/// health sampler switch it on, starts with `sampling` false. The samples `load_sample.take`
/// gives then hold no busy or total time until something else has switched the flag on.
pub fn start_server_sampling(
  sampling sampling: Bool,
  change change: fn(Settings) -> Settings,
) -> Settings {
  log_to_null()
  runtime.show_info_lines()
  runtime.keep_mailboxes_out_of_crash_reports()
  case sampling {
    True -> load_sample.start()
    False -> Nil
  }
  let settings = loaded_settings()
  let login = settings.login
  let settings =
    server.Settings(
      ..settings,
      login: server.Login(
        sts: server.Served(..login.sts, max_connections: cap_for_the_run),
        auth: server.Served(..login.auth, max_connections: cap_for_the_run),
      ),
      game: server.Served(..settings.game, max_connections: cap_for_the_run),
    )
    |> change
  let assert Ok(tree) = application.start_server(settings:)
    as "the supervision tree started"
  let assert readiness.Ready =
    readiness.await(
      probe: fn(reply) { worker.probe(store: settings.store, reply:) },
      tree: option.Some(tree.monitor),
      settings: readiness.Settings(
        within_ms: 30_000,
        attempt_ms: 2000,
        pause_ms: 250,
      ),
      files: list.append(
        genesis_prime.load_migrations(),
        genesis_prime.load_places(),
      ),
    )
    as "the database answered and holds the migrations the build has"
  settings
}

/// `on_free_ports`, with each connection's game settings changed by `change`.
pub fn with_game_settings(
  settings settings: Settings,
  change change: fn(GameSettings) -> GameSettings,
) -> Settings {
  let settings = on_free_ports(settings)
  let game = settings.game
  server.Settings(
    ..settings,
    game: server.Served(..game, settings: fn() {
      let made = game.settings()
      connection_state.Settings(..made, game: change(made.game))
    }),
  )
}

/// The server's settings over its tables and content, loaded as its start loads them.
pub fn loaded_settings() -> Settings {
  let #(tables, _count) = genesis_prime.load_tables()
  let spawns = genesis_prime.load_content(tables:)
  genesis_prime.settings(tables:, spawns:)
}

/// The settings with the three listeners on a port the operating system picks (port 0),
/// so no number is fixed and another server may be running (`ports_of` reads them).
pub fn on_free_ports(settings: Settings) -> Settings {
  let login = settings.login
  server.Settings(
    ..settings,
    login: server.Login(
      sts: server.Served(..login.sts, port: 0),
      auth: server.Served(..login.auth, port: 0),
    ),
    game: server.Served(..settings.game, port: 0),
  )
}

/// What of the server's health report a run starts it with.
pub type Health {
  /// No report: the server as the harness starts it.
  NoHealth
  /// The report's sampler alone, with no looker.
  SamplerOnly
  /// The sampler and the looker, as `genesis_prime.with_health` gives them.
  SamplerAndLook
}

/// The settings with the health report writing into `folder` as `arm` says, and as they are for
/// `NoHealth`. The sampler-only settings are `with_health`'s own with `look: None`, so the two
/// arms differ in the look alone, and in the folder each writes into.
pub fn with_health_of(
  settings settings: Settings,
  arm arm: Health,
  folder folder: String,
) -> Settings {
  let read = fn(_name) { Ok(folder) }
  case arm {
    NoHealth -> settings
    SamplerAndLook -> genesis_prime.with_health(settings:, read:)
    SamplerOnly -> {
      let with_look = genesis_prime.with_health(settings:, read:)
      let alone = health.Settings(..health_of(with_look), look: None)
      server.Settings(..with_look, health: Some(alone))
    }
  }
}

/// An empty folder at `folder`: a report an old run left in it would be read as the new run's own.
pub fn fresh_folder(folder: String) -> Nil {
  case simplifile.delete(folder) {
    Ok(Nil) | Error(simplifile.Enoent) -> Nil
    Error(error) ->
      panic as { "the old folder was removed: " <> string.inspect(error) }
  }
  load_wait_lock.expect(
    simplifile.create_directory_all(folder),
    what: "the folder was made",
  )
}

/// The health settings `with_health` put in `settings`; it puts them in when it is given a
/// folder, and the tool always gives one.
fn health_of(settings: Settings) -> health.Settings {
  case settings.health {
    Some(health) -> health
    None ->
      panic as "with_health gives the health settings when it is given a folder"
  }
}

/// The ports the settings' listeners listen on, as the listeners bound them. Run in the
/// node the server runs in.
pub fn ports_of(settings: Settings) -> Ports {
  let assert Ok(sts_port) = listener.port(settings.login.sts.listener)
    as "the STS listener has a port"
  let assert Ok(auth_port) = listener.port(settings.login.auth.listener)
    as "the auth listener has a port"
  let assert Ok(game_port) = listener.port(settings.game.listener)
    as "the game listener has a port"
  Ports(sts_port:, auth_port:, game_port:)
}

/// The server's node, started by `start_peer`.
pub type Peer

@external(erlang, "load_run_ffi", "start_peer")
pub fn start_peer() -> Peer

@external(erlang, "load_run_ffi", "stop_peer")
pub fn stop_peer(peer: Peer) -> Nil

/// Runs the function in the peer and gives what it returns.
@external(erlang, "load_run_ffi", "in_peer")
pub fn in_peer(peer: Peer, run: fn() -> a) -> a

@external(erlang, "load_run_ffi", "log_to_null")
fn log_to_null() -> Nil

@external(erlang, "load_run_ffi", "silence_crash_reports")
fn silence_crash_reports() -> Nil

/// The atom `schedulers_online`, which `system_flag` takes to change how many
/// schedulers run.
type Flag {
  SchedulersOnline
}

@external(erlang, "erlang", "system_flag")
fn system_flag(flag: Flag, value: Int) -> Int

/// An exit reason as a line: a failed assertion's message when it has one.
@external(erlang, "load_run_ffi", "describe_exit")
fn describe_exit(reason: process.ExitReason) -> String

/// Whether the exit reason holds `eaddrnotavail` anywhere: the machine had no
/// local port for the player's connect.
@external(erlang, "load_run_ffi", "no_local_port")
fn no_local_port(reason: process.ExitReason) -> Bool

/// Makes this node the load clients' node: limited to `client_schedulers`
/// schedulers, since macOS cannot pin cores and the clients share the machine
/// with the server, with the crash reports of the players silenced and the
/// sampler started. Prints what the node is. Every load run starts with it.
pub fn start_clients() -> Nil {
  let _online = system_flag(SchedulersOnline, client_schedulers)
  silence_crash_reports()
  load_sample.start()
  io.println(
    "clients: "
    <> int.to_string(client_schedulers)
    <> " schedulers; the server: all cores of this machine",
  )
}

pub fn main() -> Nil {
  start_clients()
  let maxima = list.map([1, 2], ramp)
  let assert Ok(lowest) = list.reduce(maxima, int.min)
    as "two ramps made two maxima"
  io.println(
    "maximum of each ramp: "
    <> string.join(list.map(maxima, int.to_string), ", ")
    <> "; the run's maximum is the lower: "
    <> int.to_string(lowest),
  )
}

/// One ramp on a server of its own, printing each step; its maximum.
fn ramp(run: Int) -> Int {
  io.println("ramp " <> int.to_string(run))
  let peer = start_peer()
  let settings = in_peer(peer, start_server)
  let assert Ok(started) = pog.start(genesis_prime.pool())
    as "the pool for the accounts started"
  let history =
    climb(
      peer:,
      settings:,
      pool: started.data,
      first_account: { run - 1 } * most_players * 4,
      history: [],
    )
  stop_peer(peer)
  let most = maximum(history)
  io.println(
    "ramp " <> int.to_string(run) <> " maximum: " <> int.to_string(most),
  )
  most
}

fn climb(
  peer peer: Peer,
  settings settings: Settings,
  pool pool: pog.Connection,
  first_account first_account: Int,
  history history: List(#(Int, Verdict)),
) -> List(#(Int, Verdict)) {
  case next_players(history) {
    None -> history
    Some(players) -> {
      let accounts = load_player.accounts(first: first_account, count: players)
      load_player.seed(pool:, accounts:)
      let arrival_ms = int.max(10_000, players * 1000 / arrivals_per_second)
      let outcome =
        run_step(
          ports: in_peer(peer, fn() { ports_of(settings) }),
          accounts:,
          arrival_ms:,
          hold_ms:,
          sample_server: fn() {
            in_peer(peer, fn() { load_sample.take(settings) })
          },
        )
      let verdict = load_step.judge(outcome.observation)
      io.println(describe(players:, arrival_ms:, outcome:, verdict:))
      process.sleep(settle_ms)
      climb(
        peer:,
        settings:,
        pool:,
        first_account: first_account + players,
        history: list.append(history, [#(players, verdict)]),
      )
    }
  }
}

/// One step as the lines the run prints: its players, its verdict, its numbers,
/// the processes whose mailbox never emptied, and how many players ended with
/// each reason and at which stage.
pub fn describe(
  players players: Int,
  arrival_ms arrival_ms: Int,
  outcome outcome: Outcome,
  verdict verdict: Verdict,
) -> String {
  let observation = outcome.observation
  let server = observation.server
  let peak = fn(samples: List(Sample), value: fn(Sample) -> Int) {
    list.fold(samples, 0, fn(most, sample) { int.max(most, value(sample)) })
  }
  let connections = fn(index) {
    peak(server, fn(sample) {
      list.drop(load_sample.connections(sample), index)
      |> list.first
      |> result.unwrap(0)
    })
  }
  let cores = fn(samples: List(Sample)) {
    float.round(
      100.0 *. load_sample.use_between(load_step.held(observation:, samples:)),
    )
  }
  let logins = observation.login_to_world_ms
  let pings = observation.ping_round_trip_us
  let numbers = [
    #("failed", observation.failures),
    #(
      "login-to-world p50 ms",
      load_step.percentile(values: logins, percent: 50),
    ),
    #("p99 ms", load_step.percentile(values: logins, percent: 99)),
    #("ping p50 us", load_step.percentile(values: pings, percent: 50)),
    #("p99 us", load_step.percentile(values: pings, percent: 99)),
    #("sts connections", connections(0)),
    #("auth", connections(1)),
    #("game", connections(2)),
    #("longest mailbox", peak(server, longest_mailbox)),
    #("processes waiting", peak(server, fn(s) { list.length(s.waiting) })),
    #("largest heap words", peak(server, fn(s) { s.largest_heap_words })),
    #("server cores %", cores(server)),
    #("run queue", peak(server, fn(s) { s.run_queue })),
    #("store workers waiting", peak(server, load_sample.store_waiting)),
    #("worker start us", peak(server, load_sample.worker_start_us)),
    #("memory MB", peak(server, fn(s) { s.memory_bytes }) / 1_000_000),
    #("log lines", load_sample.log_lines_between(server)),
    #("connections left", int.sum(peak_last(server))),
    #("clients cores %", cores(observation.clients)),
    #("clients run queue", peak(observation.clients, fn(s) { s.run_queue })),
    #("start lag ms", observation.start_lag_ms),
    #("players with no local port", observation.unconnected),
  ]
  let stuck =
    list.map(load_step.never_empty(observation), fn(waiting) {
      "\n  never empty: " <> waiting.described
    })
  let ended =
    list.group(outcome.failures, fn(failure) { failure.reason })
    |> dict.to_list
    |> list.map(fn(group) {
      let assert [first, ..] = group.1 as "a group has a member"
      "\n  "
      <> int.to_string(list.length(group.1))
      <> " players at "
      <> option.map(first.at, load_player.describe)
      |> option.unwrap("the pings")
      <> ": "
      <> group.0
    })
  "players "
  <> int.to_string(players)
  <> " (arriving over "
  <> int.to_string(arrival_ms / 1000)
  <> " s): "
  <> load_step.describe(verdict)
  <> "\n  "
  <> string.join(
    list.map(numbers, fn(number) { number.0 <> " " <> int.to_string(number.1) }),
    "; ",
  )
  <> string.join(list.append(stuck, ended), "")
}

fn longest_mailbox(sample: Sample) -> Int {
  list.fold(sample.waiting, 0, fn(longest, waiting) {
    int.max(longest, waiting.mailbox)
  })
}

/// The connections the last sample found open.
fn peak_last(samples: List(Sample)) -> List(Int) {
  list.last(samples)
  |> result.map(load_sample.connections)
  |> result.unwrap([])
}
