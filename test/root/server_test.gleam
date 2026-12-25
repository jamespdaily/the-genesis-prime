//// The server's supervision tree. Expected values come from these places.
//// - The tree in the doc comment of `genesis_prime/root/server`, as approved on the
////   login processes card: the pool, then the store, then the hand-off, each a
////   permanent child of a one-for-one supervisor that allows 3 restarts in
////   10 seconds; and the world subtree
////   after Sessions and before the login and game subtrees: a `rest_for_one`
////   supervisor of Maps and then the map supervisor, so Maps' restart ends
////   every map.
//// - The login's two listeners, the STS listener and then the auth listener,
////   each a permanent child that is a supervisor (Ranch's), as the doc comment
////   of `genesis_prime/root/server` draws them.
//// - The closer after the game subtree: OTP stops a supervisor's children in the
////   reverse of the order they started, so the last child stops first, which
////   the closer needs to close every listener before any connection drains.
//// - OTP's supervisor: a child that is a supervisor has no shutdown limit, and
////   a worker's limit is the milliseconds its spec states.
//// - The supervision-setting code rule (`test/code_rule/supervision_setting.
////   gleam`) checks that the code states each setting; this test reads what
////   the running supervisor holds.

import genesis_prime
import genesis_prime/map/message as map_message
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/health/health
import genesis_prime/platform/health/report.{Reading}
import genesis_prime/platform/health/tree
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/step/deadline
import genesis_prime/root/server
import genesis_prime/shared/chat/chat_tell
import genesis_prime/unit/exchange.{AskMap, TellChat, TellMap}
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor
import gleam/otp/supervision.{Permanent, Temporary}
import gleam/result
import map/map_support
import pog
import root/ask_support
import root/supervisor_flags.{Flags}
import support/already_there
import support/driven_time
import support/health_support
import support/login_support
import support/place_support
import support/recording_support
import support/supervisor_children.{type ChildSettings, ChildSettings}
import tools/log_capture
import tools/open_wait
import tools/owned_test
import unitest

pub fn the_servers_own_settings_let_the_tree_restart_3_times_in_10_seconds_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("registry")
  assert login_support.servers_settings().tree_restarts
    == server.Restarts(intensity: 3, period_s: 10)
    as "the limit the tree's doc comment states, which the settings the server starts with carry into its supervisor"
}

/// The pool, the store, the writers, the hand-off and Sessions of a started tree, each
/// found by the name its settings give it.
fn the_first_five(settings: server.Settings) -> List(process.Pid) {
  let assert Ok(pool) = process.named(settings.pool.pool_name)
    as "the pool is registered"
  let assert Ok(store) = process.named(settings.store)
    as "the store is registered"
  let assert Ok(writers) = process.named(settings.writers)
    as "the writer supervisor is registered"
  let assert Ok(hand_off) = process.named(settings.hand_off)
    as "the hand-off is registered"
  let assert Ok(sessions) = process.named(settings.sessions)
    as "Sessions is registered"
  [pool, store, writers, hand_off, sessions]
}

/// What each of the tree's thirteen children states, in start order.
fn the_fourteen_children_settings() -> List(ChildSettings) {
  [
    ChildSettings(restart: Permanent, shutdown_ms: None),
    ChildSettings(restart: Permanent, shutdown_ms: None),
    ChildSettings(restart: Permanent, shutdown_ms: None),
    ChildSettings(restart: Permanent, shutdown_ms: Some(1500)),
    ChildSettings(restart: Permanent, shutdown_ms: Some(1500)),
    ChildSettings(restart: Temporary, shutdown_ms: None),
    ChildSettings(restart: Temporary, shutdown_ms: None),
    ChildSettings(restart: Temporary, shutdown_ms: None),
    ChildSettings(restart: Temporary, shutdown_ms: None),
    ChildSettings(restart: Temporary, shutdown_ms: None),
    ChildSettings(restart: Permanent, shutdown_ms: None),
    ChildSettings(restart: Permanent, shutdown_ms: None),
    ChildSettings(restart: Permanent, shutdown_ms: None),
    ChildSettings(restart: Permanent, shutdown_ms: Some(5000)),
  ]
}

// Whole server: the tree's start order and each process's settings are those of the started tree, which only a whole node reaches
pub fn the_tree_starts_the_pool_the_store_the_writers_the_hand_off_sessions_the_world_the_two_subtrees_and_the_closer_last_in_that_order_each_with_its_settings_stated_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let settings = started.settings
  let children = supervisor_children.in_start_order(started.tree)
  assert list.take(children, 5) == the_first_five(settings)
    as "the pool starts first, then the store, the writers, the hand-off and Sessions"
  assert list.length(children) == 14
    as "the groups subtree, the guilds subtree, the channels subtree, the trades subtree, the who list's subtree, the world subtree, the login subtree, the game subtree and the closer follow Sessions"
  assert supervisor_flags.read(started.tree)
    == Flags(static_supervisor.OneForOne, 3, 10)
    as "one-for-one, 3 restarts in 10 seconds"
  assert supervisor_children.settings_in_start_order(started.tree)
    == the_fourteen_children_settings()
    as "each child is permanent except the groups, guilds, channels, trades and who list subtrees, which are temporary so one that keeps failing ends alone; the pool, the store, the writers and the eight subtrees are supervisors, the hand-off, Sessions and the closer stop within their own times"
  let assert [
    _,
    _,
    _,
    _,
    _,
    groups,
    guilds,
    channels,
    trades,
    who,
    world,
    _,
    game,
    _closer,
  ] = children
  assert supervisor_flags.read(groups)
    == Flags(static_supervisor.OneForOne, 3, 60)
    as "the groups subtree allows 3 restarts in 60 seconds"
  assert supervisor_children.settings_in_start_order(groups)
    == [
      ChildSettings(
        restart: Permanent,
        shutdown_ms: Some(settings.groups_shutdown_ms),
      ),
    ]
    as "it holds the groups service alone"
  assert supervisor_flags.read(guilds)
    == Flags(static_supervisor.OneForOne, 3, 60)
    as "the guilds subtree allows 3 restarts in 60 seconds"
  assert supervisor_children.settings_in_start_order(guilds)
    == [
      ChildSettings(
        restart: Permanent,
        shutdown_ms: Some(settings.guilds_shutdown_ms),
      ),
    ]
    as "it holds the guilds service alone"
  assert supervisor_flags.read(channels)
    == Flags(static_supervisor.OneForOne, 3, 60)
    as "the channels subtree allows 3 restarts in 60 seconds"
  assert supervisor_children.settings_in_start_order(channels)
    == [
      ChildSettings(
        restart: Permanent,
        shutdown_ms: Some(settings.channels_shutdown_ms),
      ),
    ]
    as "it holds the channels service alone"
  assert supervisor_flags.read(trades)
    == Flags(static_supervisor.OneForOne, 3, 60)
    as "the trades subtree allows 3 restarts in 60 seconds"
  assert supervisor_children.settings_in_start_order(trades)
    == [
      ChildSettings(
        restart: Permanent,
        shutdown_ms: Some(settings.trades_shutdown_ms),
      ),
    ]
    as "it holds the trades service alone"
  assert supervisor_flags.read(who)
    == Flags(static_supervisor.RestForOne, 5, 60)
    as "the who list's subtree is rest for one, so a restarted table, which loses its rows, restarts the index after it, and it allows 5 restarts in 60 seconds"
  let assert [_table, _index] = supervisor_children.in_start_order(who)
    as "the who list's subtree holds the table, then the index"
  let world_children = supervisor_children.in_start_order(world)
  let assert Ok(maps) = process.named(settings.world.maps)
    as "Maps is registered"
  let assert Ok(creature_supervisor) =
    process.named(settings.world.creature_supervisor)
    as "the creature supervisor is registered"
  let assert Ok(map_supervisor) = process.named(settings.world.map_supervisor)
    as "the map supervisor is registered"
  let assert Ok(unit_supervisor) = process.named(settings.world.unit_supervisor)
    as "the unit supervisor is registered"
  let assert [_creature_registry, _unit_registry, ..after_the_registries] =
    world_children
    as "the world subtree starts with the creatures' registry and the units'"
  assert after_the_registries
    == [maps, creature_supervisor, map_supervisor, unit_supervisor]
    as "the world subtree holds the two registries, Maps, the creature supervisor, the map supervisor, then the unit supervisor: the registries start first, so they stop last, the unit supervisor stops first so a unit takes its own stop before its map ends, and a restart of a registry, of Maps or of the creature supervisor ends every unit and map"
  assert supervisor_flags.read(world)
    == Flags(static_supervisor.RestForOne, 3, 10)
    as "rest for one, so a restarted registry or Maps, which knows no creature or map, restarts the supervisors after it, and every creature and map ends with it"
  assert supervisor_children.settings_in_start_order(world)
    == [
      ChildSettings(restart: Permanent, shutdown_ms: Some(1000)),
      ChildSettings(restart: Permanent, shutdown_ms: Some(1000)),
      ChildSettings(restart: Permanent, shutdown_ms: Some(1000)),
      ChildSettings(restart: Permanent, shutdown_ms: None),
      ChildSettings(restart: Permanent, shutdown_ms: None),
      ChildSettings(restart: Permanent, shutdown_ms: None),
    ]
    as "the two registries and Maps stop within a second; the creature, unit and map supervisors are supervisors"
  let game_children = supervisor_children.in_start_order(game)
  assert list.length(game_children) == 2
    as "the game subtree holds the registry and the game listener"
  assert supervisor_flags.read(game)
    == Flags(static_supervisor.RestForOne, 3, 10)
    as "rest for one, so a restarted registry, which knows no connection, restarts the listener after it"
  assert supervisor_children.settings_in_start_order(game)
    == [
      ChildSettings(restart: Permanent, shutdown_ms: Some(1000)),
      ChildSettings(restart: Permanent, shutdown_ms: None),
    ]
    as "the registry stops within a second; the listener is a supervisor"
  let _reason = ask_support.stop_tree(started.tree)

  // With the health setting set, the status supervisor starts first, before the pool, so the
  // report is written while the rest starts and a sampler that is gone never takes a child
  // with it (it is temporary, in a supervisor of its own that allows 3 restarts in 60 s).
  use folder <- recording_support.in_folder
  let rig = health_support.rig(folder:)
  let idle =
    health.Settings(..rig.settings, sample: fn() {
      Reading(online: 1, times: None)
    })
  let with_health =
    login_support.start_with(time:, change: fn(settings) {
      // The five names `with_health` gives the sampler, over the names these settings carry.
      let assert Some(production) =
        genesis_prime.with_health(settings:, read: fn(_name) { Ok(folder) }).health
        as "a record folder gives the health settings"
      server.Settings(
        ..settings,
        health: Some(
          health.Settings(..idle, supervisors: production.supervisors),
        ),
      )
    })
  let children = supervisor_children.in_start_order(with_health.tree)
  assert list.length(children) == 14
    as "the status supervisor is one more child than the thirteen the tree holds without it"
  let assert [status, ..thirteen] = children
    as "the tree holds the status supervisor and the thirteen"
  assert list.take(thirteen, 5) == the_first_five(with_health.settings)
    as "the pool, the store, the writers, the hand-off and Sessions follow the status supervisor in the same order"
  assert supervisor_children.settings_in_start_order(with_health.tree)
    == [
      ChildSettings(restart: Temporary, shutdown_ms: None),
      ..the_fourteen_children_settings()
    ]
    as "the status supervisor is temporary and a supervisor; the thirteen state what they state without it"
  assert supervisor_flags.read(status)
    == Flags(static_supervisor.OneForOne, 3, 60)
    as "the status supervisor is one-for-one and allows 3 restarts in 60 seconds"

  // The row of the watched names: each of the five `with_health` passes gives a live process
  // whose own count answers with a `specs` of 1 (a factory supervisor, which is safe to call),
  // and the world's registry, which is not a factory, is not among them.
  let assert Some(health.Settings(supervisors:, ..)) =
    with_health.settings.health
    as "the started settings carry the health settings"
  assert list.map(supervisors, fn(watched) { watched.key }) == tree.all()
    as "the five report keys are watched"
  list.each(supervisors, fn(watched) {
    let assert Ok(pid) = watched.find()
      as { "a process holds the name of " <> tree.key(watched.key) }
    assert process.is_alive(pid)
      as { tree.key(watched.key) <> " is a live process" }
    assert supervisor_children.specs_of(pid) == 1
      as {
        tree.key(watched.key) <> " is a factory supervisor: one specification"
      }
    assert health.children(pid, bound_ms: 60_000) |> result.is_ok
      as { tree.key(watched.key) <> " answers the sampler's count" }
  })
  let assert Ok(registry) = process.named(with_health.settings.world.maps)
    as "Maps is registered"
  assert !list.any(supervisors, fn(watched) { watched.find() == Ok(registry) })
    as "the registry of the maps is not among the five"
  login_support.stop(with_health)
}

/// The most connections a listener holds and how many acceptors it runs, as
/// Ranch reports them.
fn listener_limits(listener: process.Name(Nil)) -> #(Int, Int) {
  #(
    ask_support.max_connections_of(listener),
    list.length(ask_support.acceptors_of(listener)),
  )
}

// Whole server: the tree's listeners and the settings each process takes are those of the started tree, which no layer below holds
pub fn each_listener_holds_the_connections_its_setting_gives_with_one_acceptor_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let settings = started.settings
  assert listener_limits(settings.login.sts.listener)
    == #(login_support.sts_max_connections, 1)
    as "the STS listener: its own setting, and one acceptor, since Ranch lets one connection in past the limit for each extra acceptor"
  assert listener_limits(settings.login.auth.listener)
    == #(login_support.auth_max_connections, 1)
    as "the auth listener: its own setting, not the STS listener's"
  assert listener_limits(settings.game.listener)
    == #(login_support.game_max_connections, 1)
    as "the game listener: its own setting"
  login_support.stop(started)
}

// Whole server: the tree's listeners and the settings each process takes are those of the started tree, which no layer below holds
pub fn the_hand_off_sessions_and_the_world_take_each_inputs_time_from_the_trees_service_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let settings = started.settings
  let assert Ok(hand_off) = process.named(settings.hand_off)
    as "the hand-off is registered"
  let assert Ok(sessions) = process.named(settings.sessions)
    as "Sessions is registered"
  let assert Ok(map) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        settings.world.maps,
        MapId(world_id: 426, instance: 0),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "Maps started the map"
  let readers = driven_time.participants(time)
  assert list.contains(readers, hand_off)
    as "the hand-off reads the tree's clock for each input: it was started with the setting's service time, not its own"
  assert list.contains(readers, sessions)
    as "Sessions reads the tree's clock for each input"
  assert list.contains(readers, map.pid)
    as "a map the world started reads the tree's clock for each input"
  login_support.stop(started)
}

// ---- a tell to a map ----

pub fn a_move_is_told_to_the_run_as_moved_and_any_other_request_is_an_error_sent_to_no_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let run = process.new_subject()
  let unit = map_support.address(number: 7)
  let place = place_support.live_character_place()
  server.tell_the_run(
    run,
    AskGame(TellMap(told: map_message.Moved(unit:, place:, seq: 4))),
  )
  assert already_there.look(
      run,
      because: "tell_the_run ran in this process and sent to run",
    )
    == Ok(
      service.TellCall(
        map_message.Tells(map_message.Moved(unit:, place:, seq: 4)),
      ),
    )
    as "a move reaches the run as the map's own Moved, told with no reply"
  let logged = process.new_subject()
  let capture = log_capture.start(from: process.self(), into: logged)
  server.tell_the_run(
    run,
    AskGame(AskMap(
      map: MapId(world_id: 3460, instance: 0),
      message: map_message.Leave(unit:),
    )),
  )
  let assert #("error", _text) =
    open_wait.received(
      from: logged,
      what: "the error line for a tell that is an ask",
    )
  server.tell_the_run(
    run,
    AskGame(TellChat(tell: chat_tell.NotHeard(whisper: 1))),
  )
  let assert #("error", _text) =
    open_wait.received(
      from: logged,
      what: "the error line for a tell for a connection that is none for a map",
    )
  log_capture.stop(capture)
  assert already_there.look(
      run,
      because: "tell_the_run ran in this process, and the error line read above is its outcome",
    )
    == Error(Nil)
    as "and nothing is sent to the map"
}

/// A tell of the map is never asked: the directory has no process for it, whichever tell it is,
/// and nothing is sent or answered (a unit's tell goes through `tell_the_run`).
pub fn the_directory_has_no_process_for_a_map_tell_test() -> Nil {
  use <- owned_test.run(10_000)
  let settings =
    login_support.settings(
      pool: pog.default_config(process.new_name("pool")),
      time: driven_time.new(),
    )
  let unit = map_support.address(number: 7)
  let answered = process.new_subject()
  assert server.directory(settings)(
      AskGame(TellMap(told: map_message.Ready(unit:, seq: 4))),
      deadline.ending_at(1000),
      fn(answer) { process.send(answered, answer) },
    )
    == Error(Nil)
    as "an ask of a map tell finds no process"
  assert already_there.look(
      answered,
      because: "the directory ran in this process and answers an ask at once",
    )
    == Error(Nil)
    as "and no answer comes back"
}
