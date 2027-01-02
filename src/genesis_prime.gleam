//// Starts the server: it loads the client's game tables from the folder named
//// by GENESIS_TABLE_DIR, stopping at once with the reason when one does not
//// load, then loads the content tables (genesis_prime/root/content/content) from the database
//// named by PGHOST, PGPORT, PGUSER, PGPASSWORD and PGDATABASE into persistent
//// terms, and only then starts the supervision tree under the application's root
//// (genesis_prime/root/application), with the same database. The content load waits for
//// the database as the readiness ask does, so one that is down at start is logged
//// as unreachable and asked again until it answers, and no listener is open
//// meanwhile. Once one read of the database has returned, and the migrations the
//// database recorded are the files in priv/migrations (genesis_prime/platform/migration),
//// it prints the ready line, and it keeps the node alive until SIGTERM, which OTP
//// turns into the tree's ordered stop and then the node's. A database that lacks
//// a migration, ran a migration this build has no file for, ran an edited one,
//// has no record of its migrations or cannot be read, or holds a spawn row the
//// client would refuse, makes `main` stop with the reason and the node end with
//// status 1, with no ready line, however late the database answers.
//// It serves the client's STS and auth logins (`login`) and the game server
//// (`game`). When GENESIS_RECORD_DIR names a folder it records each connection
//// into it (genesis_prime/root/sitting).

import envoy
import genesis_prime/character/guild/guild_bank
import genesis_prime/character/quest/arrival_objective
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/tool_objective
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/content/manifest.{type Manifest}
import genesis_prime/data/message/bit_stream.{Endpoint}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/client_archive
import genesis_prime/platform/client_connection.{type Bucket}
import genesis_prime/platform/digest
import genesis_prime/platform/game_settings
import genesis_prime/platform/group_registry
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/health/health.{type Target, LookSettings, Target}
import genesis_prime/platform/health/look
import genesis_prime/platform/health/looker
import genesis_prime/platform/health/tree
import genesis_prime/platform/login/auth_connection
import genesis_prime/platform/login/sts_connection
import genesis_prime/platform/migration
import genesis_prime/platform/readiness
import genesis_prime/platform/service/service
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/socket/registry
import genesis_prime/platform/socket/script
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import genesis_prime/platform/store/worker
import genesis_prime/root/application
import genesis_prime/root/content/cave_entrance as content_cave_entrance
import genesis_prime/root/content/class_resource as content_class_resource
import genesis_prime/root/content/content
import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/root/content/game_number as content_game_number
import genesis_prime/root/content/harvest as content_harvest
import genesis_prime/root/content/loot_bag_content as content_loot_bag_content
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/place_goal_marker as content_place_goal_marker
import genesis_prime/root/content/projector_landing as content_projector_landing
import genesis_prime/root/content/server_proxy as content_server_proxy
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/standing_creature as content_standing_creature
import genesis_prime/root/content/store_catalog as content_store_catalog
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/root/content/tutorial_quest as content_tutorial_quest
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/root/content/zone_welcome as content_zone_welcome
import genesis_prime/root/server
import genesis_prime/root/sitting
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/item/worn_visual
import genesis_prime/unit/creature/creature_registry
import genesis_prime/unit/registry as unit_registry
import gleam/erlang/application as erlang_application
import gleam/erlang/atom.{type Atom}
import gleam/erlang/charlist.{type Charlist}
import gleam/erlang/process.{type Subject}
import gleam/function
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import pog
import simplifile

pub fn main() -> Nil {
  run(change: fn(settings) { settings }, say: io.println)
}

/// Starts the server as `main` does, with `change` applied to its settings
/// last (the dev start plants a frame this way). The settings record the
/// connections on the wire when GENESIS_RECORD_DIR names a folder
/// (genesis_prime/root/sitting), which stops the program with the reason when the
/// sitting cannot begin. The ready line is said through `say` (`main` prints
/// it), so a caller that starts something once the server serves does it there.
pub fn run(
  change change: fn(server.Settings) -> server.Settings,
  say say: fn(String) -> Nil,
) -> Nil {
  application.register_program()
  let #(tables, count) = load_tables()
  warn_of_unknown_color_sets(tables:)
  let spawns = load_content(tables:)
  let settings =
    with_sitting(
      settings: settings(tables:, spawns:),
      tables:,
      database: pool(),
      read: envoy.get,
      content: manifest.of(spawns),
    )
    |> with_health(read: envoy.get)
  start(settings: change(settings), tables: count, say:)
}

/// The settings, with each STS, auth and game connection recorded on the wire
/// when `read` gives GENESIS_RECORD_DIR (genesis_prime/root/sitting), and as they are
/// when it does not. The fixture is saved from a pool of its own on `database`,
/// whose name is not the settings' pool's. A sitting that cannot begin stops the
/// program with the reason, before any listener opens.
pub fn with_sitting(
  settings settings: server.Settings,
  tables tables: store.Tables,
  database database: pog.Config,
  read read: fn(String) -> Result(String, Nil),
  content content: Option(Manifest),
) -> server.Settings {
  let assert Ok(recorded) =
    try_sitting(settings:, tables:, database:, read:, content:)
    |> result.map_error(sitting.describe)
    as "the sitting could not begin"
  recorded
}

/// The settings, with the health report's sampler and the looker when `read` gives
/// GENESIS_RECORD_DIR: the sampler writes `health.rec` and the looker writes `look.rec` into that
/// folder, and nothing is written when the folder is unset or empty. The sampler's period of 5
/// seconds, the restart limit of 3 in 60 seconds and the shutdown allowance of 1 second, shared
/// by both children, are this project's guesses. The report counts the five factory supervisors
/// the settings name: the store, the writers, the creatures, the units and the maps. The tree's
/// root, status, world, login and game supervisors are not listed, because `gleam_otp` 1.3.0's
/// `static_supervisor` has no `named`, so no name finds them. A count gets 200 ms to answer,
/// which is 4 % of the 5 s period; the sampler waits for the five counts one after another, so a
/// tick that finds all five silent takes 1 s (this project's guess). The looker's period of 2
/// seconds and its two bounds of 200 ms, one for Maps' list and one for the maps' answers, are
/// this project's guesses. It asks the Maps the settings' world names.
pub fn with_health(
  settings settings: server.Settings,
  read read: fn(String) -> Result(String, Nil),
) -> server.Settings {
  case sitting.record_folder(read:) {
    None -> settings
    Some(folder) ->
      server.Settings(
        ..settings,
        health: Some(health.Settings(
          file: folder <> "/health.rec",
          counters: health.new_counters(),
          period_ms: 5000,
          schedule: health.production_schedule,
          sample: health.production_sample,
          restart_intensity: 3,
          restart_period_s: 60,
          shutdown_ms: 1000,
          handler: health.handler_id(),
          known: health.production_known(),
          supervisors: [
            health.watch(tree.Store, settings.store),
            health.watch(tree.Writers, settings.writers),
            health.watch(tree.Creatures, settings.world.creature_supervisor),
            health.watch(tree.Units, settings.world.unit_supervisor),
            health.watch(tree.Maps, settings.world.map_supervisor),
          ],
          count_bound_ms: 200,
          look: Some(
            looker.child(LookSettings(
              file: folder <> "/look.rec",
              counters: health.new_counters(),
              period_ms: 2000,
              registry_bound_ms: 200,
              ask_bound_ms: 200,
              ask_running: fn(reply) {
                world_map_registry.ask_running(
                  maps: settings.world.maps,
                  reply:,
                )
              },
              target_of: target_of_running,
              deadline: health.production_deadline,
              schedule: health.production_schedule,
              clock: health.uptime_ms,
            )),
          ),
        )),
      )
  }
}

/// A running map of the registry as the looker is given it: its map and run, and how to ask it
/// for its look.
pub fn target_of_running(running: world_map_registry.RunningMap) -> Target {
  asking(
    map: running.map,
    incarnation: running.process.incarnation,
    subject: running.process.subject,
  )
}

/// The target of the map run served through `subject`: its ask sends the map one `Look` and
/// gives the pid the looker monitors until the answer comes, or an error when nothing was sent.
/// The map's process only hands the looker a function; the looker calls it, in its own process,
/// to make the `Outcome` of the answer.
pub fn asking(
  map map: MapId,
  incarnation incarnation: Int,
  subject subject: Subject(
    service.Call(map_message.Message, map_message.Outgoing),
  ),
) -> Target {
  Target(map:, incarnation:, ask: fn(reply) {
    service.call_subject(
      subject:,
      message: map_message.Look,
      reply: fn(outgoing) { reply(fn() { outcome_of_answer(outgoing) }) },
    )
    |> result.try(fn(sent) {
      case sent {
        service.ToService(pid:) | service.ToWorker(pid:) -> Ok(pid)
        service.NoReplyInTime -> Error(Nil)
      }
    })
  })
}

/// What the looker crashes with when a map answers a `Look` with something that is no look: the
/// map's reply type holds other answers, and only `Looked` answers a `Look`.
pub const no_look_panic = "a Look was answered with something that is no look"

/// The looker's `Outcome` of a map's answer to a `Look`.
fn outcome_of_answer(outgoing: map_message.Outgoing) -> look.Outcome {
  case outgoing {
    map_message.Looked(map_look) -> outcome_of(map_look)
    map_message.Joined(..)
    | map_message.NotJoined(..)
    | map_message.Summoned(..)
    | map_message.NotSummoned(..)
    | map_message.Left
    | map_message.UnitFailedToStart(..)
    | map_message.StartsUnit(..)
    | map_message.Noticed(..)
    | map_message.Seen(..)
    | map_message.Unseen(..)
    | map_message.Relayed(..)
    | map_message.Retire
    | map_message.Walk(..)
    | map_message.Approached(..)
    | map_message.Withdrew(..)
    | map_message.PlayerDied(..)
    | map_message.ToldCreature(..)
    | map_message.CasterGone(..)
    | map_message.CopyUse(..)
    | map_message.CopyReset(..) -> panic as no_look_panic
  }
}

fn outcome_of(map_look: map_message.MapLook) -> look.Outcome {
  look.Answered(
    incarnation: map_look.incarnation,
    players: list.map(map_look.players, fn(player) {
      look.Player(
        number: unit_address.number(player.address),
        rank: unit_address.rank(player.address),
        zone: start_place.world_zone_id(player.place),
        x: start_place.x(player.place),
        y: start_place.y(player.place),
        z: start_place.z(player.place),
      )
    }),
    spawns: list.map(map_look.spawns, fn(spawn) {
      let SpawnId(id) = spawn.spawn
      look.Spawn(
        id:,
        zone: start_place.world_zone_id(spawn.place),
        x: start_place.x(spawn.place),
        y: start_place.y(spawn.place),
        z: start_place.z(spawn.place),
        state: spawn_state_of(spawn.state),
      )
    }),
  )
}

fn spawn_state_of(state: map_message.SpawnLookState) -> look.SpawnState {
  case state {
    map_message.SpawnLive -> look.Live
    map_message.SpawnRetiring -> look.Retiring
    map_message.SpawnRespawning -> look.Respawning
    map_message.SpawnReleasing -> look.Releasing
    map_message.SpawnWaitingForRestart -> look.WaitingForRestart
    map_message.SpawnFailed -> look.Failed
  }
}

/// `with_sitting`, giving the reason in place of stopping when the sitting
/// cannot begin.
pub fn try_sitting(
  settings settings: server.Settings,
  tables tables: store.Tables,
  database database: pog.Config,
  read read: fn(String) -> Result(String, Nil),
  content content: Option(Manifest),
) -> Result(server.Settings, sitting.Failure) {
  case sitting.record_folder(read:) {
    None -> Ok(settings)
    Some(folder) -> {
      use Nil <- result.map(sitting.begin(folder:, database:, read:))
      sitting.recorded(
        settings:,
        folder:,
        client_build: client_archive.target_build,
        tables_digest: store.digest(tables),
        content:,
      )
    }
  }
}

/// Loads the content tables (genesis_prime/root/content/content) into the server's own
/// persistent terms, after the client's tables and before the tree, so the
/// listeners open once the world's spawns are in place: waits for the database
/// as the readiness ask does, and stops the program with the reasons when the
/// migrations differ or any row is refused, or a spawn stands in a square with no ground
/// file in GENESIS_TERRAIN_DIR. `tables` are the server's own, which
/// the selection reads the creature tables from; the tables only it reads are
/// read beside them on this heap. Gives the key the terms are under.
pub fn load_content(tables tables: store.Tables) -> store.Key {
  let key = store.server_key()
  let more = case
    server_table.load_content_tables(over: tables, from: table_folder())
  {
    Ok(more) -> more
    Error(error) -> panic as store.describe(error)
  }
  let loaded =
    content.load(
      tables: more,
      migrations: list.append(load_migrations(), load_places()),
      pool: pool(),
      ask: ready_ask(),
      probe: content.pool_probe,
      terrain: content_terrain.folder_reader(terrain_folder()),
      language_file: language_file_path(),
      key:,
    )
  case loaded {
    Ok(Nil) -> key
    Error(error) -> panic as content.describe(error)
  }
}

/// Loads the game tables the server's rules read
/// (genesis_prime/root/table_loader/server_table) from the folder GENESIS_TABLE_DIR
/// names, once, into their named records under the server's own key, which is
/// the same in every run (genesis_prime/data/table/loader/store); a missing
/// variable or a table that does not load stops the program with the reason.
/// Gives the loaded tables, which the game connections read, and how many
/// tables there are.
pub fn load_tables() -> #(store.Tables, Int) {
  case server_table.load(from: table_folder()) {
    Ok(tables) -> #(tables, list.length(server_table.entries()))
    Error(error) -> panic as store.describe(error)
  }
}

/// Names the items whose colour set the client's tables hold no row for, which are drawn in
/// their display's own colours (`worn_visual`).
fn warn_of_unknown_color_sets(tables tables: store.Tables) -> Nil {
  case worn_visual.unknown_color_sets(tables:) {
    [] -> Nil
    items ->
      runtime.log(
        step.LogWarning,
        "these items name a colour set with no ItemColorSet row, so none is sent for them: "
          <> string.join(
          list.map(items, fn(item) { int.to_string(item.value) }),
          ", ",
        ),
        step.no_one,
      )
  }
}

/// The folder GENESIS_TABLE_DIR names, which holds the client's extracted tables;
/// a missing variable stops the program with the reason.
fn table_folder() -> String {
  folder_named(
    variable: "GENESIS_TABLE_DIR",
    holds: "the server loads the client's game tables from the folder it names",
  )
}

/// The folder GENESIS_TERRAIN_DIR names, which holds the ground files of the client's
/// area files (scripts/data/terrain_extract.py); a missing variable stops the program with the
/// reason.
fn terrain_folder() -> String {
  folder_named(
    variable: "GENESIS_TERRAIN_DIR",
    holds: "the server reads the ground's height from the files in the folder it names",
  )
}

/// The client's text file `en-US.bin`, in the folder GENESIS_CLIENT_FILES_DIR names; a missing
/// variable stops the program with the reason.
fn language_file_path() -> String {
  folder_named(
    variable: "GENESIS_CLIENT_FILES_DIR",
    holds: "the server reads the creature names from en-US.bin in the folder it names",
  )
  <> "/en-US.bin"
}

/// The folder the environment variable `variable` names; a missing variable stops the program
/// with the reason it gives.
fn folder_named(variable variable: String, holds holds: String) -> String {
  case envoy.get(variable) {
    Ok(folder) -> folder
    Error(Nil) -> panic as { variable <> " is not set; " <> holds }
  }
}

/// Reads the migration files of the application's priv/migrations once, each
/// as its name without `.sql` and the SHA-256 of its bytes, in name order,
/// which the readiness ask compares with what the database recorded. A folder
/// or a file that cannot be read stops the program with the reason.
pub fn load_migrations() -> List(migration.Migration) {
  files_of(folder: "migrations", recorded_under: "")
}

/// Reads the place files of the application's priv/places as `load_migrations`
/// reads the migrations, each recorded as `place/<name>`
/// (scripts/data/apply_migrations.sh). The server's start and the load run ask
/// for them beside the migrations, so a database that holds a place as its file
/// no longer says does not serve. A test's database holds none unless it asks.
pub fn load_places() -> List(migration.Migration) {
  files_of(folder: "places", recorded_under: "place/")
}

/// The `.sql` files directly in the folder of the application's priv, each as
/// the database records it: its name without `.sql` after `recorded_under`.
fn files_of(
  folder folder: String,
  recorded_under recorded_under: String,
) -> List(migration.Migration) {
  let assert Ok(priv) = erlang_application.priv_directory("genesis_prime")
    as "the application's priv folder was not found"
  let folder = priv <> "/" <> folder
  let assert Ok(names) = simplifile.read_directory(folder)
    as { "the folder " <> folder <> " could not be read" }
  names
  |> list.filter(string.ends_with(_, ".sql"))
  |> list.sort(string.compare)
  |> list.map(fn(file) {
    let assert Ok(bytes) = simplifile.read_bits(folder <> "/" <> file)
      as { "the file " <> folder <> "/" <> file <> " could not be read" }
    migration.Migration(
      name: recorded_under <> string.remove_suffix(file, ".sql"),
      sha256: digest.sha256(bytes),
    )
  })
}

/// Starts the supervision tree with these settings under the application's
/// root (genesis_prime/root/application), says whether the server can serve, and
/// keeps the node alive until the tree ends, which the host's SIGTERM makes
/// through OTP. It reads the migration files once, before the tree starts.
fn start(
  settings settings: server.Settings,
  tables tables: Int,
  say say: fn(String) -> Nil,
) -> Nil {
  runtime.show_info_lines()
  runtime.keep_mailboxes_out_of_crash_reports()
  option.map(settings.health, health.install)
  let migrations = list.append(load_migrations(), load_places())
  case application.start_server_unless_stopping(settings:) {
    Some(tree) ->
      serve(
        tree:,
        settings:,
        tables:,
        ready: ready_ask(),
        probe: fn(reply) { worker.probe(store: settings.store, reply:) },
        migrations:,
        say:,
      )
    None -> Nil
  }
}

/// Asks the database through `probe` until it answers, says through `say` what
/// the server can do, and keeps the node alive until the tree ends. The ready
/// line is said only when the database answered, the migrations it recorded
/// are `migrations`, and the server still serves: its tree is running and the
/// node is not stopping. A stop can begin between that check and the line
/// being said. A database that does not answer within the ask's time is logged
/// once as a warning, and the server keeps running and keeps asking, with the
/// same attempts and pauses, until the database answers or the node is
/// stopping, so a database that comes up late is checked too, and the ready
/// line is said then. A database whose migrations differ from `migrations`,
/// whenever it answers, stops `main` with the difference
/// (`migration.describe`), which ends the node with status 1; a tree that ends
/// is taken as `application.end_of` takes it. `start` calls it with the
/// server's own ask, the files it read and `io.println`; the tests call it with
/// their own.
pub fn serve(
  tree tree: application.Tree,
  settings settings: server.Settings,
  tables tables: Int,
  ready ready: readiness.Settings,
  probe probe: readiness.Probe,
  migrations migrations: List(migration.Migration),
  say say: fn(String) -> Nil,
) -> Nil {
  let outcome =
    readiness.await(
      probe:,
      tree: Some(tree.monitor),
      settings: ready,
      files: migrations,
    )
  case outcome {
    readiness.DatabaseUnreachable ->
      runtime.log(step.LogWarning, "the database is unreachable", step.no_one)
    readiness.Ready
    | readiness.MigrationsRefused(..)
    | readiness.TreeEnded(..) -> Nil
  }
  settle(outcome:, tree:, settings:, tables:, ready:, probe:, migrations:, say:)
}

/// Acts on what the readiness ask found: says the ready line, stops `main` for
/// a refusal, takes the tree's end, or, when the database has not answered,
/// asks again unless the node is stopping.
fn settle(
  outcome outcome: readiness.Outcome,
  tree tree: application.Tree,
  settings settings: server.Settings,
  tables tables: Int,
  ready ready: readiness.Settings,
  probe probe: readiness.Probe,
  migrations migrations: List(migration.Migration),
  say say: fn(String) -> Nil,
) -> Nil {
  case outcome {
    readiness.Ready -> {
      case application.serving(tree) {
        True -> say(ready_line(settings:, tables:))
        False -> Nil
      }
      application.await_tree_end(tree)
    }
    readiness.MigrationsRefused(refusal:) -> panic as migration.describe(refusal)
    readiness.DatabaseUnreachable ->
      case application.node_stopping() {
        True -> application.await_tree_end(tree)
        False ->
          settle(
            outcome: readiness.await(
              probe:,
              tree: Some(tree.monitor),
              settings: ready,
              files: migrations,
            ),
            tree:,
            settings:,
            tables:,
            ready:,
            probe:,
            migrations:,
            say:,
          )
      }
    readiness.TreeEnded(reason:) -> application.end_of(reason)
  }
}

/// How the readiness ask runs. These are the server's choice, not the
/// client's: 30 s in all, so a database that is still starting when the server
/// does has time to accept connections; each attempt waits 2 s, the length of a
/// write's send deadline, before its worker is ended; a failed attempt is asked
/// again after 250 ms, so a pool that opens its connections in a few hundred
/// milliseconds is found at once. A database that has not answered in that time
/// is asked again in windows of the same length.
fn ready_ask() -> readiness.Settings {
  readiness.Settings(within_ms: 30_000, attempt_ms: 2000, pause_ms: 250)
}

/// The ready line, the one the live-play scripts wait for.
fn ready_line(
  settings settings: server.Settings,
  tables tables: Int,
) -> String {
  "the server loaded "
  <> int.to_string(tables)
  <> " game tables and serves the STS login on port "
  <> int.to_string(settings.login.sts.port)
  <> ", the auth login on port "
  <> int.to_string(settings.login.auth.port)
  <> " and the game server on port "
  <> int.to_string(settings.game.port)
}

/// The tree's settings: the database from the environment, with Postgres's
/// own defaults for what is not set, a fresh name for each child, the
/// game tables the game connections read and the key the world's spawns are
/// kept under (`load_content`).
pub fn settings(
  tables tables: store.Tables,
  spawns spawns: store.Key,
) -> server.Settings {
  server.Settings(
    pool: pool(),
    store: process.new_name("store"),
    hand_off: process.new_name("hand_off"),
    tree_restarts: server.Restarts(intensity: 3, period_s: 10),
    hand_off_shutdown_ms: 5000,
    writers: process.new_name("writers"),
    writer_shutdown_ms: 5000,
    // The server's choice, a guess: how long a shell waits for a writer's answer before it takes
    // the recording as failed. Too short, a slow disk append ends a healthy recorded session
    // and cuts its file; too long, each shell stalls that long on every call while a writer is
    // stuck. Every call is bounded either way.
    writer_answer_ms: 5000,
    sessions: process.new_name("sessions"),
    sessions_shutdown_ms: 5000,
    groups: process.new_name("groups"),
    guilds: process.new_name("guilds"),
    groups_shutdown_ms: 5000,
    guilds_shutdown_ms: 5000,
    guilds_limits: guilds_rule.rule(influence: guild_bank.limits(tables:)).settings,
    channels: process.new_name("channels"),
    channels_shutdown_ms: 5000,
    channels_limits: channels_rule.rule().settings,
    trades: process.new_name("trades"),
    trades_shutdown_ms: 5000,
    registry: registry.new(),
    service_time: service_shell.real_time(),
    who: who(),
    world: world(spawns),
    send_deadline_ms: 2000,
    connection_shutdown_ms: 5000,
    login: login(),
    game: game(tables:, spawns:),
    health: None,
  )
}

/// The who list's names and times. The index has 5 s to stop, as every service has. Its start waits 2 s
/// for the table's rows, a guess: a table that is up answers at once, so a longer wait only keeps a
/// supervisor that cannot restart anything waiting on a table that is not answering.
fn who() -> server.Who {
  server.Who(
    table: process.new_name("who_table"),
    index: process.new_name("who_index"),
    index_shutdown_ms: 5000,
    rows_call_ms: 2000,
  )
}

/// The world subtree's names, and its times: a watch's call to Maps may take
/// 5 s, the same as an ask, and a map and a creature have 5 s to stop. A creature
/// that no player has seen for 60 s stops, and each map looks for one every 10
/// s: the idle stop is the server's choice, since no one sees a stopped creature
/// and the delay only bounds how often a spawn starts and stops as a player
/// walks by. The world stands the creatures of the spawns the content load put
/// under `spawns`. Recording is off; `run` turns it on.
fn world(spawns: store.Key) -> server.World {
  server.World(
    maps: process.new_name("maps"),
    map_supervisor: process.new_name("map_supervisor"),
    maps_call_ms: 5000,
    maps_reach: function.identity,
    map_shutdown_ms: 5000,
    creatures: creature_registry.new(),
    map_tells: group_registry.new(label: "map_tells"),
    creature_supervisor: process.new_name("creature_supervisor"),
    creature_shutdown_ms: 5000,
    units: unit_registry.new(),
    unit_supervisor: process.new_name("unit_supervisor"),
    unit_shutdown_ms: 5000,
    // The server's choice, a guess: a unit that has not begun this long after its start holds
    // writes for a character that is not coming.
    unit_entry_deadline_ms: 10_000,
    idle_stop_ms: 60_000,
    sweep_ms: 10_000,
    spawns:,
  )
}

/// The database pool's three sizes. The values are the server's choice, not
/// the client's, and are pog's own defaults: the load run's two runs of
/// 2026-11-02 (see `game_max_connections`) never had a store worker waiting
/// for the pool, so no measurement asks for others.
pub type PoolSettings {
  PoolSettings(
    /// How many connections the pool keeps open: pog's default, 10.
    pool_size: Int,
    /// How long, in milliseconds, a checkout may wait in the queue before the
    /// queue counts as slow: pog's default, 50.
    queue_target: Int,
    /// How long, in milliseconds, checkouts must stay slower than
    /// `queue_target` before the pool doubles it and starts dropping checkouts
    /// past it: pog's default, 1000.
    queue_interval: Int,
  )
}

/// The server's pool sizes.
pub const pool_settings =
  PoolSettings(pool_size: 10, queue_target: 50, queue_interval: 1000)

/// The database pool's configuration with the server's pool sizes
/// (`pool_settings`): PGHOST (an IPv6 address when it holds a colon), PGPORT,
/// PGUSER, PGPASSWORD and PGDATABASE, with Postgres's own defaults for what is
/// not set.
pub fn pool() -> pog.Config {
  pool_with(sizes: pool_settings)
}

/// The database pool's configuration with these pool sizes, and the
/// connection's settings from the environment as `pool` reads them.
pub fn pool_with(sizes sizes: PoolSettings) -> pog.Config {
  let pool =
    pog.default_config(process.new_name("database_pool"))
    |> pog.pool_size(sizes.pool_size)
    |> pog.queue_target(sizes.queue_target)
    |> pog.queue_interval(sizes.queue_interval)
  let pool =
    from_environment(pool, "PGHOST", fn(pool, host) {
      pool
      |> pog.host(host)
      |> pog.ip_version(case string.contains(host, ":") {
        True -> pog.Ipv6
        False -> pog.Ipv4
      })
    })
  let pool = from_environment(pool, "PGUSER", pog.user)
  let pool = from_environment(pool, "PGDATABASE", pog.database)
  let pool = case envoy.get("PGPORT") {
    Ok(text) ->
      case int.parse(text) {
        Ok(port) -> pog.port(pool, port)
        Error(Nil) -> panic as "PGPORT is not a port number"
      }
    Error(Nil) -> pool
  }
  from_environment(pool, "PGPASSWORD", fn(pool, password) {
    pog.password(pool, Some(password))
  })
}

/// The pool's setting from an environment variable, or the pool as it is
/// when the variable is not set.
fn from_environment(
  pool: pog.Config,
  variable: String,
  set: fn(pog.Config, String) -> pog.Config,
) -> pog.Config {
  case envoy.get(variable) {
    Ok(value) -> set(pool, value)
    Error(Nil) -> pool
  }
}

/// The realm's id, the same in the auth server's hand-off and the game
/// server's hello and character list.
const realm_id = 1

/// How long an ask to the store, the hand-off, Sessions or a map may take, in
/// every rule.
const ask_deadline_ms = 5000

/// How many connections each listener holds at once is the server's choice: half
/// of 4,800, the most players a step of the load run (`load/load_run`)
/// kept up with, in two runs on 2026-11-02 on an Apple M2 Max (12 cores, 32 GB,
/// macOS 26.7.1) that also ran the clients on four of its schedulers, with
/// Postgres 18.6 and the pool below. Each player held one connection on each
/// listener, so each listener's cap is a connection for each of 2,400 players.
/// Nothing on the server failed a line up to 4,800 players (login to world 5 ms
/// at the 99th percentile, ping 7 ms, at most 7% of the cores, no mailbox that
/// never emptied, no store worker waiting); the run's next step, 6,400, was
/// the clients' limit, since this machine ran out of local ports at about 5,400
/// players, so 4,800 is a floor of what the server takes. The rate below
/// stays at the client's own.
const sts_max_connections = 2400

const auth_max_connections = 2400

const game_max_connections = 2400

/// `per_second` 4 holds the ping (one each 500 ms, so 2 a second) and a handful
/// of requests; one ask, 5 s, so 4 * 5 = 20.
fn sts_rate() -> Bucket {
  rate(
    burst: 20,
    per_second: 4,
    longest_wait_ms: sts_connection.longest_wait_ms(ask_deadline_ms:),
  )
}

/// The same 4 a second; two asks in a row, 10 s, so 4 * 10 = 40.
fn auth_rate() -> Bucket {
  rate(
    burst: 40,
    per_second: 4,
    longest_wait_ms: auth_connection.longest_wait_ms(ask_deadline_ms:),
  )
}

/// A client that dashes sends one 0x637 per rendered frame for 500 ms
/// (GameFormula 268 and 283, UpdatePlayerMovement 0x1403a25c0), capped by
/// `video.framerateMax`, 120 by default and at most 180 (0x140c3fea0), unless
/// vertical sync is on, which has no cap (RunFramePass 0x1400094f0). So
/// `per_second` is the server's guess: 540 frames of a 540 Hz display, 8 of the
/// movement timer, 2 pings and the 20 every other frame together peaked at in a
/// live session (test/wire_recording/2026-11-28-dash-frame-times.txt) make 570,
/// rounded up to 600. Two asks in a row and the claim's retries, 2 * 5 s + 5 *
/// 100 ms = 10.5 s, so 600 * 10.5 = 6,300.
fn game_rate() -> Bucket {
  rate(
    burst: 6300,
    per_second: 600,
    longest_wait_ms: game_connection.longest_wait_ms(ask_deadline_ms:),
  )
}

/// A rule's rate bucket, or a stop with the reason when the values are refused:
/// `per_second` is what a client may send in a second and `burst` what it may
/// send at once. A rule counts the frames that wait for an ask only when the ask
/// is answered, so `burst` holds what a client sends at the rate through the
/// rule's longest wait (`client_connection.bucket` refuses less).
fn rate(
  burst burst: Int,
  per_second per_second: Int,
  longest_wait_ms longest_wait_ms: Int,
) -> Bucket {
  case client_connection.bucket(burst:, per_second:, longest_wait_ms:) {
    Ok(bucket) -> bucket
    Error(refused) -> panic as client_connection.describe_refusal(refused)
  }
}

/// The port the game server listens on and the auth server hands clients to:
/// the client's default.
const game_port = 24_000

/// The realm's name, GENESIS_REALM_NAME: the one the auth server hands each
/// client to and a whisper's realm name must equal.
fn realm_name() -> String {
  case envoy.get("GENESIS_REALM_NAME") {
    Ok(name) -> name
    Error(Nil) ->
      panic as "GENESIS_REALM_NAME is not set; it names the realm the auth server hands each client to"
  }
}

/// The login's listeners from the environment: GENESIS_GAME_ADDRESS, the IPv4
/// address the client reaches the game server at, and GENESIS_REALM_NAME; the
/// ports are the client's defaults (6600, 23115), each key good for 60 s and
/// each ask given 5 s. Recording is off and nothing is planted; `run` turns
/// recording on, and the dev start (dev/tools/dev_start) plants.
fn login() -> server.Login {
  let address = case envoy.get("GENESIS_GAME_ADDRESS") {
    Ok(text) ->
      case ipv4_number(text) {
        Ok(address) -> address
        Error(Nil) ->
          panic as "GENESIS_GAME_ADDRESS is not an IPv4 address such as 127.0.0.1"
      }
    Error(Nil) ->
      panic as "GENESIS_GAME_ADDRESS is not set; the auth server hands each client to the game server at this IPv4 address"
  }
  let realm_name = realm_name()
  server.Login(
    sts: server.Served(
      listener: process.new_name("sts_listener"),
      port: 6600,
      max_connections: sts_max_connections,
      settings: sts_connection.Settings(
        ask_deadline_ms:,
        game_token_lifetime_ms: 60_000,
        rate: sts_rate(),
      ),
      wire_recorder: None,
      scripts: script.operating_system,
      players: script.operating_system_player,
    ),
    auth: server.Served(
      listener: process.new_name("auth_listener"),
      port: 23_115,
      max_connections: auth_max_connections,
      settings: auth_connection.Settings(
        realm: auth_connection.Realm(
          id: realm_id,
          name: realm_name,
          game_server: Endpoint(address:, port: game_port),
        ),
        ask_deadline_ms:,
        session_key_lifetime_ms: auth_connection.session_key_lifetime_ms,
        planted: None,
        rate: auth_rate(),
      ),
      wire_recorder: None,
      scripts: script.operating_system,
      players: script.operating_system_player,
    ),
  )
}

/// The game server's listener: the client's default port, the game settings from the
/// environment (genesis_prime/platform/game_settings, which stops the server at start with the
/// reason when a variable's value is refused), and the function that makes each connection's
/// settings (`game_connection_settings`). Recording is off; `run` turns it on.
fn game(
  tables tables: store.Tables,
  spawns spawns: store.Key,
) -> server.Served(fn() -> game_connection.Settings) {
  let game = case game_settings.from_environment(envoy.get) {
    Ok(game) -> game
    Error(refusal) -> panic as game_settings.describe(refusal)
  }
  let realm_name = realm_name()
  let rate = game_rate()
  server.Served(
    listener: process.new_name("game_listener"),
    port: game_port,
    max_connections: game_max_connections,
    // Holds the content's key and no content: the function is in the listener's options,
    // which Ranch copies out of its ETS table into every connection.
    settings: fn() {
      game_connection_settings(tables:, spawns:, game:, realm_name:, rate:)
    },
    wire_recorder: None,
    scripts: script.operating_system,
    players: script.operating_system_player,
  )
}

/// The settings of a game connection over the content the load put under `spawns`'s key: the
/// realm the auth server hands clients to, 12 characters in the list's field (a server choice:
/// the client keeps it in a global no Lua reads, so any value is safe, opcode.0x117), the game
/// tables, each ask given 5 s and the load's content. Each connection makes them in its own
/// process as it starts, and the start makes them once for the world: each content value is
/// the load's persistent term, which the caller refers to and does not copy.
fn game_connection_settings(
  tables tables: store.Tables,
  spawns spawns: store.Key,
  game game: game_settings.GameSettings,
  realm_name realm_name: String,
  rate rate: Bucket,
) -> game_connection.Settings {
  connection_state.Settings(
    realm_id:,
    max_characters: 12,
    game:,
    realm_name:,
    // Naming the load's key, so the rules read the built dungeons the load put.
    tables: store.with_content(tables:, key: spawns),
    ask_deadline_ms:,
    rate:,
    class_resources: content_class_resource.classes(key: spawns),
    server_proxies: content_server_proxy.proxies(key: spawns),
    zone_welcomes: content_zone_welcome.zone_welcomes(key: spawns),
    vendors: content_vendor.vendors(key: spawns),
    drops: content_creature_drop.lists(key: spawns),
    bag_contents: content_loot_bag_content.contents(key: spawns),
    store_catalog: content_store_catalog.catalog(key: spawns),
    harvest: content_harvest.content(key: spawns),
    creature_sets: content_creature_set.sets(key: spawns),
    numbers: content_game_number.numbers(key: spawns),
    visibility: content_spawn.visibility(key: spawns),
    tutorial_chain: content_tutorial_quest.chain(key: spawns),
    projector_landings: content_projector_landing.landings(key: spawns),
    cave_pads: content_cave_entrance.pads(key: spawns),
    reused_unit_objectives: content_spawn.reused_unit_objectives(key: spawns),
    loaded_spawns: content_spawn.loaded_spawns(key: spawns),
    bind_places: content_spawn.bind_places(key: spawns),
    arrival_objectives: objective_set.read(
      key: spawns,
      table: arrival_objective.table,
    ),
    held_objectives: objective_set.read(
      key: spawns,
      table: held_objective.table,
    ),
    script_rows: objective.ScriptRows(
      kills: objective_set.read(key: spawns, table: kill_objective.table),
      clicks: objective_set.read(key: spawns, table: click_objective.table),
      tools: objective_set.read(key: spawns, table: tool_objective.table),
      virtual_panes: content_spawn.virtual_pane_objectives(key: spawns),
      virtual_presses: content_spawn.virtual_press_objectives(key: spawns),
      uncountable_hidden: objective_set.read(
        key: spawns,
        table: objective.uncountable_hidden_table,
      ),
      stored_places: content_place_goal_marker.places(key: spawns),
      touches: content_standing_creature.touch_goals(key: spawns),
    ),
  )
}

/// The 32-bit number of an IPv4 address written as four decimal numbers of
/// 0 to 255, so 127.0.0.1 is 0x7F000001.
fn ipv4_number(text: String) -> Result(Int, Nil) {
  parse_ipv4(charlist.from_string(text))
  |> result.map(fn(octets) {
    let #(first, second, third, fourth) = octets
    first * 16_777_216 + second * 65_536 + third * 256 + fourth
  })
  |> result.replace_error(Nil)
}

/// OTP's strict parse of four decimal numbers separated by dots.
@external(erlang, "inet", "parse_ipv4strict_address")
fn parse_ipv4(address: Charlist) -> Result(#(Int, Int, Int, Int), Atom)
