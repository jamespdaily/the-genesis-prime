//// A node of its own that serves the server's tree on a database of the test's
//// own, as `gleam run` starts the server: the application first, then this
//// module's `main`, which starts the tree under the application's root and
//// serves it (`genesis_prime.serve`). The tests start it, send it SIGTERM or
//// let it fail, and read what it printed and how it ended.
////
//// Each mode is one way the node is made to run:
//// - `Serving`: the database answers, so the node prints the ready line.
//// - `UnreachableDatabase`: the pool's port has no database, so the readiness
////   ask keeps asking.
//// - `LateDatabase`: the database the node is given does not exist yet and the
////   readiness ask gives up after a second, so the node logs the database as
////   unreachable and keeps asking until the test makes the database.
//// - `SlowStop`: Sessions is suspended, so a stop takes its shutdown time, and
////   the probe answers as soon as the node is stopping, so the answer comes
////   while the tree is still ending.
//// - `StoppedBeforeTree`: `main` waits until the application's root has ended
////   before it starts the tree, as a SIGTERM that comes while the tables load
////   and ends the root first does.
//// - `GivesUp`: the hand-off is killed once more than the tree's restart
////   intensity allows, in a restart period of an hour, so the tree ends with
////   `shutdown` while the node runs however far apart the kills fall.
////
//// The node records the connections of its STS listener on the wire into the
//// folder it is given, and in `Serving` mode holds one connection open to it,
//// so there is a connection to record.

import envoy
import genesis_prime
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/migration.{Recorded}
import genesis_prime/platform/readiness
import genesis_prime/platform/service/service.{type Sent, ToWorker}
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/socket/listener
import genesis_prime/platform/socket/script
import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/worker.{type Probed, Reached}
import genesis_prime/root/application
import genesis_prime/root/server
import gleam/erlang/process
import gleam/io
import gleam/option.{None, Some}
import pog
import root/ask_support
import simplifile
import support/database_support
import support/event_wait
import support/guilds_rule_support
import support/login_settings_support
import support/login_support
import support/recording_support
import tools/open_wait

/// A node the calling process started, as the test sees it. Every function that
/// takes one is called by that process.
pub type Node

/// How the node is made to run.
pub type Mode {
  Serving
  UnreachableDatabase
  LateDatabase
  SlowStop
  StoppedBeforeTree
  GivesUp
}

/// Starts the node in `mode`, recording Sessions into `folder`, on the
/// migrated database `database`, and gives the node. The node ends when the
/// calling process does.
pub fn start(
  mode mode: Mode,
  folder folder: String,
  database database: String,
) -> Node {
  start_node("root@serving_node", [
    #("SERVING_MODE", mode_name(mode)),
    #("SERVING_FOLDER", folder),
    #("SERVING_DATABASE", database),
  ])
}

/// Whether the node printed `text` before it ended. The wait has no limit of
/// its own: a node that neither prints it nor ends keeps the test waiting past
/// its deadline, which warns and names this wait (`open_wait`).
pub fn await_output(node node: Node, text text: String) -> Bool {
  open_wait.named("the node to print \"" <> text <> "\"", fn() {
    printed(node, text)
  })
}

/// Whether the node printed `text` before it was `age_ms` old. A node that has neither printed it
/// nor ended by then is killed, so its exit status and what it printed are there to read, and the
/// answer is false.
pub fn await_output_before(
  node node: Node,
  text text: String,
  age_ms age_ms: Int,
) -> Bool {
  open_wait.named("the node to print \"" <> text <> "\" before it is old", fn() {
    printed_before(node, text, age_ms)
  })
}

@external(erlang, "serving_node_ffi", "await_output_before")
fn printed_before(node: Node, text: String, age_ms: Int) -> Bool

@external(erlang, "serving_node_ffi", "await_output")
fn printed(node: Node, text: String) -> Bool

/// Everything the node has printed that the caller has read.
@external(erlang, "serving_node_ffi", "output")
pub fn output(node: Node) -> String

/// Sends the node SIGTERM, as the host does.
@external(erlang, "serving_node_ffi", "terminate")
pub fn terminate(node: Node) -> Nil

/// The node's exit status, once it has ended. The wait has no limit of its own:
/// a node that does not end keeps the test waiting past its deadline, which
/// warns and names this wait.
pub fn await_exit(node: Node) -> Int {
  open_wait.named("the node to end", fn() { exit_status(node) })
}

@external(erlang, "serving_node_ffi", "await_exit")
fn exit_status(node: Node) -> Int

/// Starts a node that runs `module`'s `main` as `gleam run` starts a program,
/// with `environment` added to the test VM's own. The node ends when the
/// calling process does. `start` is the node of this module; `real_start_node`
/// is the server's own `run`.
@external(erlang, "serving_node_ffi", "start")
pub fn start_node(module: String, environment: List(#(String, String))) -> Node

/// `start_node` with `arguments` given to the module's program, as `gleam run -- ARGS` gives
/// them.
@external(erlang, "serving_node_ffi", "start")
pub fn start_node_with(
  module: String,
  environment: List(#(String, String)),
  arguments: List(String),
) -> Node

fn mode_name(mode: Mode) -> String {
  case mode {
    Serving -> "serving"
    UnreachableDatabase -> "unreachable_database"
    LateDatabase -> "late_database"
    SlowStop -> "slow_stop"
    StoppedBeforeTree -> "stopped_before_tree"
    GivesUp -> "gives_up"
  }
}

fn mode_of(name: String) -> Mode {
  case name {
    "serving" -> Serving
    "unreachable_database" -> UnreachableDatabase
    "late_database" -> LateDatabase
    "slow_stop" -> SlowStop
    "stopped_before_tree" -> StoppedBeforeTree
    "gives_up" -> GivesUp
    _ -> panic as "SERVING_MODE names no mode"
  }
}

fn variable(name: String) -> String {
  let assert Ok(value) = envoy.get(name) as "the node's variable is set"
  value
}

/// The server's settings for a tree that runs as the release's does: the
/// connections on the operating system's script, the services on real service
/// time, a send deadline of 300 ms, a call to Maps of 2 s and an ask of 5 s.
pub fn real_settings(pool pool: pog.Config) -> server.Settings {
  let base =
    login_support.settings_over(
      pool:,
      scripts: script.operating_system,
      players: script.operating_system_player,
      service_time: service_shell.real_time(),
    )
  let made = login_settings_support.game_settings()
  server.Settings(
    ..base,
    send_deadline_ms: 300,
    connection_shutdown_ms: 1000,
    world: server.World(..base.world, maps_call_ms: 2000),
    login: server.Login(
      sts: server.Served(
        ..base.login.sts,
        settings: login_settings_support.sts_settings(),
      ),
      auth: server.Served(
        ..base.login.auth,
        settings: login_settings_support.auth_settings(),
      ),
    ),
    game: server.Served(..base.game, settings: fn() { made }),
  )
}

/// What the node runs.
pub fn main() -> Nil {
  application.register_program()
  let mode = mode_of(variable("SERVING_MODE"))
  let pool =
    database_support.config(
      for: database_support.settings(),
      database: variable("SERVING_DATABASE"),
      pool_name: process.new_name("pool"),
      pool_size: 2,
    )
  let pool = case mode {
    UnreachableDatabase -> pog.port(pool, 1)
    Serving | LateDatabase | SlowStop | StoppedBeforeTree | GivesUp -> pool
  }
  let base = real_settings(pool:)
  let settings =
    server.Settings(
      ..base,
      login: server.Login(
        ..base.login,
        sts: server.Served(
          ..base.login.sts,
          wire_recorder: Some(
            recording_support.wire_recorder(folder: variable("SERVING_FOLDER")),
          ),
        ),
      ),
      sessions_shutdown_ms: 3000,
      groups: process.new_name("groups"),
      guilds: process.new_name("guilds"),
      groups_shutdown_ms: 3000,
      guilds_shutdown_ms: 3000,
      guilds_limits: guilds_rule.rule(influence: guilds_rule_support.influence).settings,
      channels: process.new_name("channels"),
      channels_shutdown_ms: 3000,
      channels_limits: channels_rule.rule().settings,
      trades: process.new_name("trades"),
      trades_shutdown_ms: 3000,
      tree_restarts: case mode {
        GivesUp -> gives_up_restarts
        Serving
        | UnreachableDatabase
        | LateDatabase
        | SlowStop
        | StoppedBeforeTree -> base.tree_restarts
      },
    )
  runtime.show_info_lines()
  case mode {
    StoppedBeforeTree -> {
      io.println("waiting for the stop")
      await_root_ended()
    }
    Serving | UnreachableDatabase | LateDatabase | SlowStop | GivesUp -> Nil
  }
  case application.start_server_unless_stopping(settings:) {
    Some(tree) -> serve_tree(mode:, settings:, tree:)
    None -> Nil
  }
}

/// Serves the started tree in `mode`.
fn serve_tree(
  mode mode: Mode,
  settings settings: server.Settings,
  tree tree: application.Tree,
) -> Nil {
  io.println("the tree started")
  let ready =
    readiness.Settings(
      within_ms: case mode {
        LateDatabase -> 1000
        Serving
        | UnreachableDatabase
        | SlowStop
        | StoppedBeforeTree
        | GivesUp -> 60_000
      },
      attempt_ms: 2000,
      pause_ms: 100,
    )
  let probe = fn(reply) { worker.probe(store: settings.store, reply:) }
  case mode {
    Serving -> hold_a_connection(settings)
    UnreachableDatabase
    | LateDatabase
    | SlowStop
    | StoppedBeforeTree
    | GivesUp -> Nil
  }
  case mode {
    Serving | UnreachableDatabase | LateDatabase | StoppedBeforeTree ->
      genesis_prime.serve(
        tree:,
        settings:,
        tables: 0,
        ready:,
        probe:,
        migrations: genesis_prime.load_migrations(),
        say: io.println,
      )
    SlowStop -> {
      let assert Ok(sessions) = process.named(settings.sessions)
        as "Sessions runs"
      let assert True = ask_support.suspend_process(sessions)
        as "Sessions was suspended"
      genesis_prime.serve(
        tree:,
        settings:,
        tables: 0,
        ready:,
        probe: probe_after_stop,
        migrations: [],
        say: io.println,
      )
    }
    GivesUp -> {
      let _killer = process.spawn(fn() { give_up(settings) })
      genesis_prime.serve(
        tree:,
        settings:,
        tables: 0,
        ready:,
        probe:,
        migrations: genesis_prime.load_migrations(),
        say: io.println,
      )
    }
  }
}

/// Connects to the STS listener and holds the connection open, and says so
/// once its recording is on disk: the recording's file exists once the
/// shell has taken the socket, so the node says it only after that.
fn hold_a_connection(settings: server.Settings) -> Nil {
  let assert Ok(port) = listener.port(settings.login.sts.listener)
    as "the STS listener has a port"
  let _client =
    process.spawn(fn() {
      let assert Ok(_socket) = ask_support.connecting(port:)
        as "the node connected to its STS listener"
      await_recording(variable("SERVING_FOLDER"))
      io.println("a connection is recorded")
      process.sleep_forever()
    })
  Nil
}

/// Waits until the folder holds a recording, asking every millisecond. The wait
/// has no limit of its own: the node ends with the test that started it.
fn await_recording(folder: String) -> Nil {
  event_wait.until("the connection's recording in the folder", fn() {
    let assert Ok(names) = simplifile.read_directory(folder)
      as "the recording folder reads"
    names != []
  })
}

/// Kills the hand-off one more time than the tree restarts in its period, each
/// time it has been restarted, so the tree gives up.
fn give_up(settings: server.Settings) -> Nil {
  kill_hand_off(settings, settings.tree_restarts.intensity + 1)
}

/// The tree's limit in `GivesUp`: the server's three restarts, in a period of
/// an hour, so the kills count together however far apart the machine spreads
/// them.
const gives_up_restarts = server.Restarts(intensity: 3, period_s: 3600)

fn kill_hand_off(settings: server.Settings, times: Int) -> Nil {
  let assert Ok(pid) = process.named(settings.hand_off) as "the hand-off runs"
  process.kill(pid)
  case times > 1 {
    True -> {
      let _restarted =
        ask_support.await_new_pid(name: settings.hand_off, not: pid)
      kill_hand_off(settings, times - 1)
    }
    False -> Nil
  }
}

/// A probe that answers `Reached`, with no migrations recorded (the node's
/// `serve` holds none), once the node is stopping, so the answer comes after
/// the stop has begun.
fn probe_after_stop(reply: fn(Probed) -> Nil) -> Result(Sent, Nil) {
  io.println("probing")
  let pid =
    // Not linked to main: the readiness ask ends this worker when it gives up
    // on the attempt, and that exit must not reach main.
    process.spawn_unlinked(fn() {
      await_stop()
      reply(Reached(recorded: Recorded([])))
    })
  Ok(ToWorker(pid:))
}

/// Waits until the application's root has ended.
fn await_root_ended() -> Nil {
  event_wait.until("the application's root to end", root_ended)
}

@external(erlang, "serving_node_ffi", "root_ended")
fn root_ended() -> Bool

fn await_stop() -> Nil {
  event_wait.until("the node to be stopping", application.node_stopping)
}
