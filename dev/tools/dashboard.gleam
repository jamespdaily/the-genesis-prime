//// The dashboard: a web page on this Mac that shows how the play server is
//// doing. `gleam run -m tools/dashboard` in a worktree of main starts
//// it, prints one URL, and serves until it is stopped. The page opens only
//// with the key made at this start (`dashboard/access`, `dashboard/secret`):
//// the URL printed is the one way in.
////
//// ```text
//// start ──► key ──► entry file written (private, not yet published)
////                         │
////          supervisor ────┼── (rebuilt together, commander first)
////                         │     commander ──► runs control.sh through a worker of its factory
////                         │     factory of the commander's workers (one per command)
////                         │     poller of the state script ──► Overview, Developer and Controls runtimes' readings
////                         │     factory of the Overview's runtimes (one per tab)
////                         │     factory of the Developer page's runtimes (one per tab)
////                         │     factory of the Controls page's runtimes (one per tab) ──► asks the commander
////                         ├── (rebuilt together, followers first)
////                         │     follower of each log file ──► Logs runtimes' lines
////                         │     follower of each container's log (reads through podman)
////                         │     factory of the Logs page's runtimes (one per tab)
////                         ├── (rebuilt together, the cache first)
////                         │     ground cache (named) ──► Map runtimes' figures, ground pictures
////                         │     factory of the Map page's runtimes (one per tab)
////                         ├── (rebuilt together, the runner first)
////                         │     coverage runner (named) ──► reads the checkout's key and runs the coverage tool for it while a page is open
////                         │     factory of the runner's workers (one per read, one per run)
////                         │     factory of the Coverage page's runtimes (one per tab) ──► joins the runner
////                         └── mist on 127.0.0.1:PORT ── web.handle ──► answer
////                                                           │ upgrade of a page
////                                                  websocket ── a runtime of that page, its own
////                                                           │ a ground picture
////                                                  ground_route ── asks the cache from the request's process
////                         │
////                   entry file published, URL printed
//// ```
////
//// - The settings come from `GENESIS_HOME` (else the user's `.genesis-prime`,
////   as `client_folder.home` says), `GENESIS_DASHBOARD_PORT` (default 7700) and
////   `GENESIS_CLIENT_FILES_DIR` (else `client-files` under the home). The
////   state script is `scripts/workflow/play_service/state.sh` of the worktree the dashboard
////   runs from; it is run with `GENESIS_HOME` set to the settings' home.
//// - A poller that dies is rebuilt together with the Overview's, the Developer
////   page's and the Controls page's runtimes (so is each factory after the one
////   that dies), and a log follower that dies with the Logs page's runtimes,
////   whose sockets then close, so every open page reconnects and subscribes
////   again instead of showing its last reading or lines as if they were fresh.
//// - The commander runs `scripts/workflow/play_service/control.sh` of the
////   worktree, with `GENESIS_HOME` set to the settings' home, through a worker
////   that waits for it to end and sends it no signal (`script.run_to_end`): the
////   script's own update lock is the one guard of a command. A commander that
////   dies is rebuilt with its workers' factory and the pages, and an offer it
////   held is gone; a command that was running is not known to the new commander,
////   and the update lock refuses the next one while the script still runs.
//// - The Logs page follows `play-service.log` and `play-service.launchd.log`
////   inside the settings' home, which the updater's scripts write, and the
////   containers `genesis-play` and `genesis-play-postgres` through `podman`
////   (found on the search path at the start; a start without one shows each
////   container's log as unreadable, with that reason).
//// - The start refuses, with its reason, when the port is busy (two dashboards
////   must not run) and when the key cannot be kept, whether the entry file
////   cannot be written or cannot be published (a key that cannot be kept must
////   not be served).
//// - The Map page's zones are made once at the start from the terrain folder, the
////   World table and the language file; a folder that cannot be listed, or a
////   language entry that is damaged, leaves the page with no zone and the log
////   says why. The tables and the language file are read once in `main`: a
////   failure there is printed, and the page shows `World <id>` or no worlds.
//// - A cache that dies is rebuilt together with the Map page's runtimes, whose
////   sockets then close, so a page does not keep a picture's figures the new cache
////   has not made.
//// - The coverage runner runs `scripts/workflow/play_service/coverage.sh` of the
////   worktree, with `GENESIS_HOME` set to the settings' home, through a worker of
////   its factory: `key` while a page is subscribed and `run` for a key it has not
////   run (`coverage_runner`, `coverage_reading`). A runner that dies is rebuilt
////   with its factory, which ends the worker and, through the script, the tool;
////   what it kept is gone and the tool runs again for the next page. A factory
////   that dies leaves the runner and its kept run as they are, and closes the
////   Coverage page's sockets, so each open tab connects again and is told what
////   the runner holds. The Coverage page's runtimes are rebuilt with the runner
////   as the Map page's are with the cache, and a page that is open when the
////   runner is rebuilt reconnects the same way.
//// - A websocket's runtime is started only after the gate allows the upgrade,
////   so a refused handshake costs nothing; the runtime is stopped when the
////   socket closes.

import envoy
import genesis_prime/data/client_folder
import genesis_prime/data/language_file.{type LanguageFile}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/world.{type World}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import gleam/bytes_tree
import gleam/crypto
import gleam/erlang/process.{type Pid, type Subject}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/static_supervisor
import gleam/otp/supervision
import gleam/result
import lustre
import mist.{type Connection, type ResponseData}
import simplifile
import tools/dashboard/access.{type Gate, Gate}
import tools/dashboard/commander
import tools/dashboard/container_follow
import tools/dashboard/container_log
import tools/dashboard/control
import tools/dashboard/controls
import tools/dashboard/coverage
import tools/dashboard/coverage_runner
import tools/dashboard/developer
import tools/dashboard/follow
import tools/dashboard/ground_cache
import tools/dashboard/ground_route
import tools/dashboard/ground_zones.{type Zone}
import tools/dashboard/host
import tools/dashboard/log_lines
import tools/dashboard/logs
import tools/dashboard/map
import tools/dashboard/overview
import tools/dashboard/page.{type Page}
import tools/dashboard/script
import tools/dashboard/secret
import tools/dashboard/socket
import tools/dashboard/subscribers
import tools/dashboard/web
import tools/dev_exit
import tools/table_folder

/// Where the dashboard listens, keeps its entry file and reads what it serves
/// (the client's fonts and the folder of the client's ground files, one folder for
/// each asset), which script reports the play service, which script stops,
/// starts and restarts it, the clock (monotonic milliseconds) that stamps the
/// poller's readings and the commander's inputs, how often the state is read and
/// how long a read may run before it is ended, how often the log files are read, the
/// `podman` program the container logs are read through, how often they are
/// read and how long one call of it may run, and who is told of the log
/// followers' reads and drops (the containers' included). The Map page's zones
/// are the asset folders of the terrain folder, with the worlds of the World
/// table that stand on them and their names from the language file; its two
/// deadlines are how long a request waits for a picture and how long a page
/// waits for a picture's figures.
pub type Settings {
  Settings(
    port: Int,
    genesis_home: String,
    client_fonts_folder: String,
    terrain_folder: String,
    worlds: List(World),
    language: Option(LanguageFile),
    picture_deadline_ms: Int,
    figures_deadline_ms: Int,
    stylesheet_folder: String,
    state_script: String,
    control_script: String,
    clock_ms: fn() -> Int,
    poll_interval_ms: Int,
    read_deadline_ms: Int,
    log_interval_ms: Int,
    podman_path: String,
    container_interval_ms: Int,
    container_call_deadline_ms: Int,
    coverage_script: String,
    coverage_key_deadline_ms: Int,
    coverage_run_deadline_ms: Int,
    coverage_interval_ms: Int,
    coverage_text_max_bytes: Int,
  )
}

/// A dashboard that is serving: its gate, its owner process, the factory of
/// each page's runtimes, the poller the Overview subscribes to and the
/// followers of the log files and the containers the Logs page subscribes to.
pub type Running {
  Running(
    gate: Gate,
    owner: Pid,
    runtimes: socket.Runtimes(Subject(host.Message), overview.Message),
    developer_runtimes: socket.Runtimes(
      Subject(host.Message),
      developer.Message,
    ),
    controls_runtimes: socket.Runtimes(controls.Start, controls.Message),
    log_runtimes: socket.Runtimes(logs.Followers, logs.Message),
    poller: Subject(host.Message),
    commander: process.Name(commander.Message),
    updater_log: Subject(follow.Message),
    launchd_log: Subject(follow.Message),
    server_log: Subject(container_follow.Message),
    database_log: Subject(container_follow.Message),
    ground_cache: process.Name(ground_cache.Message),
    map_runtimes: socket.Runtimes(map.Start, map.Message),
    coverage_runtimes: socket.Runtimes(coverage.Start, coverage.Message),
    coverage_runner: process.Name(coverage_runner.Message),
    coverage_workers: process.Name(
      factory_supervisor.Message(coverage_runner.Job, Nil),
    ),
    zones: List(Zone),
  )
}

/// Why the dashboard did not start.
pub type StartError {
  ListenerNotStarted(reason: actor.StartError)
  EntryNotKept(reason: secret.EntryError)
}

/// Why the settings could not be read from the environment.
type SettingsError {
  PortNotANumber(text: String)
}

/// What the start says: lines for the log, which never hold the key, and the
/// one line to print, which holds the entry URL.
pub type Report {
  Report(log_lines: List(String), print_line: String)
}

/// The port the dashboard listens on when nothing sets it.
const default_port = 7700

/// How often a Coverage page reads the clock to say how old the kept run is: a
/// display choice, as the age is shown in seconds, minutes or hours.
const coverage_tick_ms = 10_000

/// The pages of the dashboard, in the order of the navigation.
pub fn pages() -> List(Page) {
  [
    overview.page(),
    logs.page(),
    map.page(),
    developer.page(),
    controls.page(),
    coverage.page(),
  ]
}

/// Reads the settings from the environment.
fn settings_from_environment() -> Result(Settings, SettingsError) {
  use port <- result.try(case envoy.get("GENESIS_DASHBOARD_PORT") {
    Error(Nil) -> Ok(default_port)
    Ok(text) -> int.parse(text) |> result.replace_error(PortNotANumber(text:))
  })
  Ok(Settings(
    port:,
    genesis_home: client_folder.home(),
    client_fonts_folder: client_folder.client_files_path() <> "/UI/Fonts",
    terrain_folder: table_folder.terrain_path(),
    worlds: worlds_from_tables(),
    language: language_from_file(),
    picture_deadline_ms: 30_000,
    figures_deadline_ms: 30_000,
    stylesheet_folder: "dev/tools/dashboard",
    state_script: "scripts/workflow/play_service/state.sh",
    control_script: "scripts/workflow/play_service/control.sh",
    clock_ms: runtime.monotonic_ms,
    poll_interval_ms: host.interval_ms,
    read_deadline_ms: host.deadline_ms,
    log_interval_ms: follow.interval_ms,
    // A name no search finds is run as it is, and its read says it was not found.
    podman_path: result.unwrap(script.find_on_path("podman"), "podman"),
    container_interval_ms: container_follow.interval_ms,
    container_call_deadline_ms: container_follow.call_deadline_ms,
    coverage_script: "scripts/workflow/play_service/coverage.sh",
    // The four limits that follow are guesses, not measured (a run took 304 s
    // once, with the compile; a key read is a few git calls; the tool printed
    // 162,420 and 184,191 bytes):
    coverage_key_deadline_ms: 10_000,
    coverage_run_deadline_ms: 900_000,
    coverage_interval_ms: 60_000,
    coverage_text_max_bytes: 1_000_000,
  ))
}

/// The worlds of the server's tables, read once from the folder of the client's
/// extracted tables. Only the World table is read: the Map page uses no other, and
/// reading every server table delays the start by seconds. With no tables the Map
/// page has no zone that shows a world, and the reason is printed.
fn worlds_from_tables() -> List(World) {
  case
    store.read(
      from: table_folder.path(),
      entries: [world.entry()],
      requirements: [],
      derivations: [],
    )
  {
    Ok(tables) -> world.all(tables)
    Error(error) -> {
      io.println_error(
        "dashboard: the Map page has no worlds, the tables could not be read: "
        <> store.describe(error),
      )
      []
    }
  }
}

/// The client's language file, read once. Without it the Map page names a world
/// `World <id>`, and the reason is printed.
fn language_from_file() -> Option(LanguageFile) {
  case language_file.read_file(file: client_folder.language_path()) {
    Ok(file) -> Some(file)
    Error(failure) -> {
      io.println_error(
        "dashboard: the Map page has no world names, the language file could not be read: "
        <> language_file.describe_failure(failure),
      )
      None
    }
  }
}

/// The zones of the Map page, made once: the asset folders of the terrain folder
/// with the worlds that stand on them. A folder that cannot be listed or a
/// language entry that is damaged leaves no zone, and the log says why.
fn zones_of(settings: Settings) -> List(Zone) {
  let found =
    ground_zones.folders(terrain_folder: settings.terrain_folder)
    |> result.map_error(fn(error) {
      "the terrain folder "
      <> settings.terrain_folder
      <> " cannot be listed: "
      <> simplifile.describe_error(error)
    })
    |> result.try(fn(folders) {
      ground_zones.of(
        worlds: settings.worlds,
        folders:,
        language: settings.language,
      )
      |> result.map_error(fn(refusal) {
        "the language file refuses an entry: "
        <> language_file.describe(refusal:)
      })
    })
  case found {
    Ok(zones) -> zones
    Error(reason) -> {
      runtime.log(
        step.LogWarning,
        "the dashboard's Map page has no zone, " <> reason,
        step.no_one,
      )
      []
    }
  }
}

/// Starts the dashboard, linked to the caller: a new key, the entry file, the
/// page's runtime factory and the web server. A start that returns an error
/// leaves nothing serving and the entry file of an earlier start as it was.
pub fn start(settings settings: Settings) -> Result(Running, StartError) {
  let gate =
    Gate(key: secret.make(crypto.strong_random_bytes), port: settings.port)
  use pending <- result.try(
    secret.prepare_entry(
      home: settings.genesis_home,
      url: access.entry_url(gate),
    )
    |> result.map_error(EntryNotKept),
  )
  let runtimes_name = process.new_name("dashboard_runtimes")
  let developer_runtimes_name = process.new_name("dashboard_developer_runtimes")
  let poller_name = process.new_name("dashboard_poller")
  let poller = process.named_subject(poller_name)
  let commander_name = process.new_name("dashboard_commander")
  let commander_workers_name = process.new_name("dashboard_commander_workers")
  let controls_runtimes_name = process.new_name("dashboard_controls_runtimes")
  let log_runtimes_name = process.new_name("dashboard_log_runtimes")
  let ground_cache_name = process.new_name("dashboard_ground_cache")
  let map_runtimes_name = process.new_name("dashboard_map_runtimes")
  let coverage_runtimes_name = process.new_name("dashboard_coverage_runtimes")
  let coverage_runner_name = process.new_name("dashboard_coverage_runner")
  let coverage_workers_name = process.new_name("dashboard_coverage_workers")
  let zones = zones_of(settings)
  let updater_name = process.new_name("dashboard_updater_log")
  let launchd_name = process.new_name("dashboard_launchd_log")
  let server_name = process.new_name("dashboard_server_log")
  let database_name = process.new_name("dashboard_database_log")
  let followers =
    logs.Followers(
      updater: process.named_subject(updater_name),
      launchd: process.named_subject(launchd_name),
      server: process.named_subject(server_name),
      database: process.named_subject(database_name),
    )
  let context =
    web.Context(
      gate:,
      pages: pages(),
      zones:,
      read_file: fn(path) {
        simplifile.read_bits(path) |> result.replace_error(Nil)
      },
      client_fonts_folder: settings.client_fonts_folder,
      stylesheet_folder: settings.stylesheet_folder,
    )
  // Bound here, not read from `settings` inside the handler: the handler's closure
  // is copied into every connection's process, and `settings` holds every world
  // row and the language file.
  let served =
    Served(
      runtimes_name:,
      developer_runtimes_name:,
      controls_runtimes_name:,
      controls_start: controls.Start(poller:, commander: commander_name),
      poller:,
      log_runtimes_name:,
      followers:,
      ground_cache: ground_cache_name,
      picture_deadline_ms: settings.picture_deadline_ms,
      map_runtimes_name:,
      map_start: map.Start(
        zones:,
        cache: ground_cache_name,
        deadline_ms: settings.figures_deadline_ms,
      ),
      coverage_runtimes_name:,
      coverage_start: coverage.Start(
        runner: coverage_runner_name,
        clock_ms: settings.clock_ms,
        tick_ms: coverage_tick_ms,
      ),
    )
  let server =
    mist.new(fn(request) { respond(context:, served:, request:) })
    |> mist.bind(access.loopback)
    |> mist.port(settings.port)
    |> mist.after_start(fn(_port, _scheme, _address) { Nil })
  let poller_settings =
    host.Settings(
      start_read: host.script_reader(
        path: settings.state_script,
        environment: [#("GENESIS_HOME", settings.genesis_home)],
        deadline_ms: settings.read_deadline_ms,
      ),
      now_ms: settings.clock_ms,
      interval_ms: settings.poll_interval_ms,
      deadline_ms: settings.read_deadline_ms,
      arm: subscribers.send_after,
    )
  let commander_settings =
    commander.Settings(
      now_ms: settings.clock_ms,
      arm: subscribers.send_after,
      token: fn() { secret.make(crypto.strong_random_bytes) },
      runner: fn(action) {
        script.run_to_end(
          path: settings.control_script,
          arguments: [control.script_action(action)],
          environment: [#("GENESIS_HOME", settings.genesis_home)],
        )
      },
      workers: commander_workers_name,
    )
  let log_follower = fn(source) {
    let assert Ok(file_name) = log_lines.file_name(source)
      as "the updater's log and launchd's log are files"
    follow.Settings(
      source:,
      path: settings.genesis_home <> "/" <> file_name,
      reader: follow.file_reader(),
      interval_ms: settings.log_interval_ms,
      arm: subscribers.send_after,
    )
  }
  let container_follower = fn(source) {
    let assert Ok(container) = container_log.container_name(source)
      as "the server's log and the database's are containers'"
    container_follow.Settings(
      source:,
      start_read: container_follow.podman_reader(
        podman: settings.podman_path,
        container:,
        call_deadline_ms: settings.container_call_deadline_ms,
      ),
      interval_ms: settings.container_interval_ms,
      deadline_ms: container_follow.read_deadline_ms(
        call_deadline_ms: settings.container_call_deadline_ms,
      ),
      arm: subscribers.send_after,
    )
  }
  let coverage_settings =
    coverage_runner.Settings(
      script: settings.coverage_script,
      environment: [#("GENESIS_HOME", settings.genesis_home)],
      key_deadline_ms: settings.coverage_key_deadline_ms,
      run_deadline_ms: settings.coverage_run_deadline_ms,
      interval_ms: settings.coverage_interval_ms,
      text_max_bytes: settings.coverage_text_max_bytes,
      now_ms: settings.clock_ms,
      arm: subscribers.send_after,
      workers: coverage_workers_name,
    )
  let start_tree = fn() {
    static_supervisor.new(static_supervisor.OneForOne)
    |> static_supervisor.restart_tolerance(intensity: 3, period: 5)
    |> static_supervisor.add(
      static_supervisor.new(static_supervisor.RestForOne)
      |> static_supervisor.restart_tolerance(intensity: 3, period: 5)
      |> static_supervisor.add(commander.supervised(
        settings: commander_settings,
        name: commander_name,
      ))
      |> static_supervisor.add(commander.worker_factory(
        name: commander_workers_name,
      ))
      |> static_supervisor.add(host.supervised(
        settings: poller_settings,
        name: poller_name,
      ))
      |> static_supervisor.add(page_factory(overview.app(), runtimes_name))
      |> static_supervisor.add(page_factory(
        developer.app(),
        developer_runtimes_name,
      ))
      |> static_supervisor.add(page_factory(
        controls.app(),
        controls_runtimes_name,
      ))
      |> static_supervisor.supervised,
    )
    |> static_supervisor.add(
      static_supervisor.new(static_supervisor.RestForOne)
      |> static_supervisor.restart_tolerance(intensity: 3, period: 5)
      |> static_supervisor.add(follow.supervised(
        settings: log_follower(log_lines.UpdaterLog),
        name: updater_name,
      ))
      |> static_supervisor.add(follow.supervised(
        settings: log_follower(log_lines.LaunchdLog),
        name: launchd_name,
      ))
      |> static_supervisor.add(container_follow.supervised(
        settings: container_follower(log_lines.ServerLog),
        name: server_name,
      ))
      |> static_supervisor.add(container_follow.supervised(
        settings: container_follower(log_lines.DatabaseLog),
        name: database_name,
      ))
      |> static_supervisor.add(page_factory(logs.app(), log_runtimes_name))
      |> static_supervisor.supervised,
    )
    |> static_supervisor.add(
      static_supervisor.new(static_supervisor.RestForOne)
      |> static_supervisor.restart_tolerance(intensity: 3, period: 5)
      |> static_supervisor.add(ground_cache.supervised(
        settings: ground_cache.Settings(
          zones: list.map(zones, fn(zone) { zone.folder }),
          make: ground_cache.from_folder(
            terrain_folder: settings.terrain_folder,
          ),
        ),
        name: ground_cache_name,
      ))
      |> static_supervisor.add(page_factory(map.app(), map_runtimes_name))
      |> static_supervisor.supervised,
    )
    |> static_supervisor.add(
      static_supervisor.new(static_supervisor.RestForOne)
      |> static_supervisor.restart_tolerance(intensity: 3, period: 5)
      |> static_supervisor.add(coverage_runner.supervised(
        settings: coverage_settings,
        name: coverage_runner_name,
      ))
      |> static_supervisor.add(coverage_runner.worker_factory(
        name: coverage_workers_name,
      ))
      |> static_supervisor.add(page_factory(
        coverage.app(),
        coverage_runtimes_name,
      ))
      |> static_supervisor.supervised,
    )
    |> static_supervisor.add(mist.supervised(server))
    |> static_supervisor.start
  }
  case start_owner(start_tree) {
    Error(reason) -> {
      secret.discard(pending)
      Error(ListenerNotStarted(reason))
    }
    Ok(#(owner, tree)) ->
      case secret.publish(pending) {
        Ok(Nil) ->
          Ok(Running(
            gate:,
            owner:,
            runtimes: factory_supervisor.get_by_name(runtimes_name),
            developer_runtimes: factory_supervisor.get_by_name(
              developer_runtimes_name,
            ),
            controls_runtimes: factory_supervisor.get_by_name(
              controls_runtimes_name,
            ),
            log_runtimes: factory_supervisor.get_by_name(log_runtimes_name),
            poller:,
            commander: commander_name,
            updater_log: followers.updater,
            launchd_log: followers.launchd,
            server_log: followers.server,
            database_log: followers.database,
            ground_cache: ground_cache_name,
            map_runtimes: factory_supervisor.get_by_name(map_runtimes_name),
            coverage_runtimes: factory_supervisor.get_by_name(
              coverage_runtimes_name,
            ),
            coverage_runner: coverage_runner_name,
            coverage_workers: coverage_workers_name,
            zones:,
          ))
        Error(reason) -> {
          stop_tree(owner:, tree:)
          secret.discard(pending)
          Error(EntryNotKept(reason))
        }
      }
  }
}

/// Starts the tree in a process of its own, which traps exits so that a tree
/// that fails to start comes back as an error and not as an exit signal to the
/// caller. The tree stands while the caller lives: the owner ends when the
/// caller or the tree does, and the tree then stops with it. Gives the owner
/// and the tree's supervisor.
fn start_owner(
  start_tree: fn() ->
    Result(actor.Started(static_supervisor.Supervisor), actor.StartError),
) -> Result(#(Pid, Pid), actor.StartError) {
  let caller = process.self()
  let reply = process.new_subject()
  process.spawn_unlinked(fn() {
    process.trap_exits(True)
    case start_tree() {
      Error(reason) -> process.send(reply, Error(reason))
      Ok(started) -> {
        let caller_down = process.monitor(caller)
        process.send(reply, Ok(#(process.self(), started.pid)))
        process.new_selector()
        |> process.select_specific_monitor(caller_down, fn(_down) { Nil })
        |> process.select_trapped_exits(fn(_exit) { Nil })
        |> process.selector_receive_forever
      }
    }
  })
  process.receive_forever(reply)
}

/// Stops a tree that started: ends its owner, the supervisor's parent, and
/// waits until the supervisor has stopped its children, so the port is free
/// when this returns.
fn stop_tree(owner owner: Pid, tree tree: Pid) -> Nil {
  let tree_down = process.monitor(tree)
  process.kill(owner)
  process.new_selector()
  |> process.select_specific_monitor(tree_down, fn(_down) { Nil })
  |> process.selector_receive_forever
}

/// What the start says about a dashboard with this gate.
pub fn start_report(gate gate: Gate) -> Report {
  Report(
    log_lines: [
      "dashboard: serving on "
        <> access.origin(gate.port)
        <> ", for this Mac only",
      "dashboard: the entry URL is in the entry file under the dashboard folder of GENESIS_HOME",
    ],
    print_line: "Open the dashboard: " <> access.entry_url(gate),
  )
}

/// The factory of one page's runtimes, one per open tab, under the name that
/// page's websocket looks up. A runtime that dies is not restarted: its tab
/// reconnects and gets a new one.
fn page_factory(
  app: lustre.App(argument, model, message),
  name: process.Name(
    factory_supervisor.Message(
      argument,
      Subject(lustre.RuntimeMessage(message)),
    ),
  ),
) {
  lustre.factory(app)
  |> factory_supervisor.restart_strategy(supervision.Temporary)
  |> factory_supervisor.restart_tolerance(intensity: 3, period: 5)
  |> factory_supervisor.named(name)
  |> factory_supervisor.supervised
}

/// How many page runtimes are alive, of every page.
pub fn runtime_count(running running: Running) -> Int {
  factory_supervisor.count_children(running.runtimes)
  + factory_supervisor.count_children(running.developer_runtimes)
  + factory_supervisor.count_children(running.controls_runtimes)
  + factory_supervisor.count_children(running.log_runtimes)
  + factory_supervisor.count_children(running.map_runtimes)
  + factory_supervisor.count_children(running.coverage_runtimes)
}

/// What the pages' runtimes are started with and where their factories are
/// named: the Overview's and the Developer page's by the poller, the Controls
/// page's by the poller and the commander, the Logs page's by the log followers,
/// the Map page's by the zones and the cache, the Coverage page's by the runner
/// and the runner's clock; and what a request for a ground picture asks the
/// cache with.
type Served {
  Served(
    runtimes_name: process.Name(
      factory_supervisor.Message(
        Subject(host.Message),
        Subject(lustre.RuntimeMessage(overview.Message)),
      ),
    ),
    developer_runtimes_name: process.Name(
      factory_supervisor.Message(
        Subject(host.Message),
        Subject(lustre.RuntimeMessage(developer.Message)),
      ),
    ),
    controls_runtimes_name: process.Name(
      factory_supervisor.Message(
        controls.Start,
        Subject(lustre.RuntimeMessage(controls.Message)),
      ),
    ),
    controls_start: controls.Start,
    poller: Subject(host.Message),
    log_runtimes_name: process.Name(
      factory_supervisor.Message(
        logs.Followers,
        Subject(lustre.RuntimeMessage(logs.Message)),
      ),
    ),
    followers: logs.Followers,
    ground_cache: process.Name(ground_cache.Message),
    picture_deadline_ms: Int,
    map_runtimes_name: process.Name(
      factory_supervisor.Message(
        map.Start,
        Subject(lustre.RuntimeMessage(map.Message)),
      ),
    ),
    map_start: map.Start,
    coverage_runtimes_name: process.Name(
      factory_supervisor.Message(
        coverage.Start,
        Subject(lustre.RuntimeMessage(coverage.Message)),
      ),
    ),
    coverage_start: coverage.Start,
  )
}

fn respond(
  context context: web.Context,
  served served: Served,
  request request: Request(Connection),
) -> Response(ResponseData) {
  case web.handle(context, request) {
    web.Answer(answer) ->
      response.map(answer, fn(body) {
        mist.Bytes(bytes_tree.from_bit_array(body))
      })
    web.GroundPicture(asset) ->
      response.map(
        ground_route.serve(
          cache: served.ground_cache,
          asset:,
          deadline_ms: served.picture_deadline_ms,
        ),
        fn(body) { mist.Bytes(bytes_tree.from_bit_array(body)) },
      )
    web.Upgrade(upgraded_page) ->
      case upgraded_page.key {
        page.OverviewKey ->
          upgraded(
            runtimes_name: served.runtimes_name,
            argument: served.poller,
            request:,
          )
        page.LogsKey ->
          upgraded(
            runtimes_name: served.log_runtimes_name,
            argument: served.followers,
            request:,
          )
        page.MapKey ->
          upgraded(
            runtimes_name: served.map_runtimes_name,
            argument: served.map_start,
            request:,
          )
        page.DeveloperKey ->
          upgraded(
            runtimes_name: served.developer_runtimes_name,
            argument: served.poller,
            request:,
          )
        page.ControlsKey ->
          upgraded(
            runtimes_name: served.controls_runtimes_name,
            argument: served.controls_start,
            request:,
          )
        page.CoverageKey ->
          upgraded(
            runtimes_name: served.coverage_runtimes_name,
            argument: served.coverage_start,
            request:,
          )
      }
  }
}

/// The websocket of a page whose runtimes are in the factory named
/// `runtimes_name`.
fn upgraded(
  runtimes_name runtimes_name: process.Name(
    factory_supervisor.Message(
      argument,
      Subject(lustre.RuntimeMessage(message)),
    ),
  ),
  argument argument: argument,
  request request: Request(Connection),
) -> Response(ResponseData) {
  let rebuilding = fn() {
    response.new(503) |> response.set_body(mist.Bytes(bytes_tree.new()))
  }
  case process.named(runtimes_name) {
    Ok(_) ->
      case
        socket.upgrade(
          request:,
          runtimes: factory_supervisor.get_by_name(runtimes_name),
          argument:,
        )
      {
        Ok(upgraded) -> upgraded
        // A runtime that did not start, as a factory that ended does not start
        // one: the client asks again, and the log says why it did not start.
        Error(not_started) -> {
          runtime.log(
            step.LogWarning,
            "the dashboard answered 503, "
              <> socket.describe_not_started(not_started),
            step.no_one,
          )
          rebuilding()
        }
      }
    // The page runtimes are being rebuilt; the client asks again.
    Error(Nil) -> rebuilding()
  }
}

/// Starts the dashboard, prints its URL and serves until the VM stops.
pub fn main() -> Nil {
  case settings_from_environment() {
    Error(PortNotANumber(text)) ->
      fail("GENESIS_DASHBOARD_PORT is not a number: " <> text)
    Ok(settings) ->
      case start(settings:) {
        Error(error) -> fail(describe(error, settings))
        Ok(running) -> {
          let report = start_report(gate: running.gate)
          list.each(report.log_lines, io.println_error)
          io.println(report.print_line)
          // The dashboard serves until its owner ends.
          let owner_down = process.monitor(running.owner)
          process.new_selector()
          |> process.select_specific_monitor(owner_down, fn(_down) { Nil })
          |> process.selector_receive_forever
          fail("the dashboard stopped")
        }
      }
  }
}

fn fail(message: String) -> Nil {
  io.println_error("dashboard: " <> message)
  dev_exit.halt(1)
}

fn describe(error: StartError, settings: Settings) -> String {
  case error {
    ListenerNotStarted(_) ->
      "could not listen on "
      <> access.loopback
      <> ":"
      <> int.to_string(settings.port)
      <> "; another dashboard may be running, or GENESIS_DASHBOARD_PORT names a port in use"
    EntryNotKept(secret.FolderNotPrepared(folder:, reason:)) ->
      "could not make "
      <> folder
      <> " private: "
      <> simplifile.describe_error(reason)
    EntryNotKept(secret.FileNotWritten(path:, reason:))
    | EntryNotKept(secret.FileNotPublished(path:, reason:)) ->
      "could not write " <> path <> ": " <> simplifile.describe_error(reason)
  }
}
