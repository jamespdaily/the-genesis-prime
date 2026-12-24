//// `scripts/workflow/play_service/control.sh`: stops, starts or restarts the play server or
//// the play database while it holds the updater's lock. Run under `/bin/bash` against the
//// fake `podman` and `lsof` (`play_service_support`): no test stops anything real. The
//// expected calls are the plan of the step's issue (Jim said yes on 2026-12-05 to: a database
//// stop or restart stops the server first, every control is refused while an update deploys or
//// a live sitting holds the lock, a server stop stays stopped until a start), the hold
//// `stop.sh --hold` writes (stop.sh line 25) and `start.sh` releases (start.sh line 15), and
//// the lock rules of `update.sh` (its lock is taken over when its owner is gone, and is
//// released by a trap).

import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import scripts/workflow/play_service/play_service_support.{type Scene, Answer} as support
import simplifile
import tools/owned_test
import unitest

const server = support.server_container

const database = support.database_container

const script = "scripts/workflow/play_service/control.sh"

/// The six actions the script takes.
const actions = [
  "server-stop", "server-start", "server-restart", "database-stop",
  "database-start", "database-restart",
]

/// Runs `control.sh` with this action; a database that does not accept at once is asked
/// again with no pause, and no game port is held.
fn run(scene: Scene, action: String) -> support.Ran {
  support.run_script_with(scene:, script:, arguments: [action], extra: quick)
}

const quick = [
  #("GENESIS_PLAY_POLL_SECONDS", "0"),
  #("GENESIS_PORT_WAIT_SECONDS", "0"),
]

/// Plants what the plan's calls find. The fake keeps no state, so each key answers for the
/// moment its reader asks: the server container runs or not when the plan begins
/// (`running.`) and is at rest when `database.sh stop` reads its status (`status.`), which
/// comes after a stop of it; the database runs when `database.sh stop` reads its status and
/// is stopped at the first ask of `running.` (a start asks) only when `database_stopped`,
/// then runs at every later ask, as a started container does: `start.sh`, which asks again
/// after `database.sh start`, must not start it a second time.
fn plant_plan(
  scene: Scene,
  server_runs server_runs: Bool,
  database_stopped database_stopped: Bool,
) -> Nil {
  support.plant_environment(scene)
  support.plant(scene:, key: "network.exists", answer: support.quiet)
  support.plant_status(scene:, name: server, status: "exited")
  support.plant(
    scene:,
    key: "running." <> server,
    // `podman container inspect --format {{.State.Running}}` prints true or false.
    answer: Answer(
      ..support.quiet,
      output: string.lowercase(bool.to_string(server_runs)) <> "\n",
    ),
  )
  support.plant_status(scene:, name: database, status: "running")
  support.plant(
    scene:,
    key: "running." <> database,
    answer: case database_stopped {
      True -> Answer(..support.quiet, exits: [1, 0], output: "true\n")
      False -> Answer(..support.quiet, output: "true\n")
    },
  )
  list.each([server, database], fn(name) {
    support.plant(scene:, key: support.stop(name), answer: support.quiet)
    support.plant(scene:, key: support.start(name), answer: support.quiet)
  })
  support.plant(scene:, key: support.ready, answer: support.quiet)
  // lsof finds no listener on the game ports.
  support.plant(
    scene:,
    key: support.connections,
    answer: Answer(..support.quiet, exits: [1]),
  )
}

/// The calls that stop or start a container, in order: the plan's effects.
fn changes(scene: Scene) -> List(String) {
  list.filter(support.calls(scene), fn(call) {
    string.starts_with(call, "podman stop")
    || string.starts_with(call, "podman start")
  })
}

/// A row of the plan: the action, whether the server container runs when it begins, whether
/// the database is found stopped by a start, whether the hold stands before, the calls that
/// stop or start a container in order, and whether the hold stands after.
type Row {
  Row(
    name: String,
    action: String,
    server_runs: Bool,
    database_stopped: Bool,
    held_before: Bool,
    calls: List(String),
    held_after: Bool,
  )
}

pub fn control_sh_runs_each_actions_calls_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let stop_server = "podman stop --time 60 " <> server
  let start_server = "podman start " <> server
  let stop_database = "podman stop --time 60 " <> database
  let start_database = "podman start " <> database
  let rows = [
    Row("a server stop", "server-stop", True, False, False, [stop_server], True),
    // The hold is released by the server's start, so the updater looks after it again.
    Row(
      "a server start",
      "server-start",
      False,
      False,
      True,
      [start_server],
      False,
    ),
    Row(
      "a server restart",
      "server-restart",
      True,
      False,
      False,
      [stop_server, start_server],
      False,
    ),
    Row(
      "a database stop with the server running",
      "database-stop",
      True,
      False,
      False,
      [stop_server, stop_database],
      True,
    ),
    Row(
      "a database stop with the server stopped",
      "database-stop",
      False,
      False,
      False,
      [stop_database],
      True,
    ),
    // The database's start leaves the hold: the server stays stopped until its own start.
    Row(
      "a database start",
      "database-start",
      False,
      True,
      True,
      [start_database],
      True,
    ),
    Row(
      "a database restart with the server running",
      "database-restart",
      True,
      True,
      False,
      [stop_server, stop_database, start_database, start_server],
      False,
    ),
    // A server that was already stopped is not started: control.sh did not stop it.
    Row(
      "a database restart with the server stopped",
      "database-restart",
      False,
      True,
      False,
      [stop_database, start_database],
      True,
    ),
  ]
  list.each(rows, fn(row) {
    use scene <- support.with_scene
    plant_plan(
      scene,
      server_runs: row.server_runs,
      database_stopped: row.database_stopped,
    )
    case row.held_before {
      True -> support.plant_hold(scene)
      False -> Nil
    }
    let ran = run(scene, row.action)
    assert ran.status == 0
      as {
        row.name
        <> ": it ended with "
        <> int.to_string(ran.status)
        <> ": "
        <> ran.output
      }
    assert changes(scene) == row.calls
      as { row.name <> ": " <> string.join(support.calls(scene), "; ") }
    assert support.is_held(scene) == row.held_after
      as { row.name <> ": the hold is as it should be" }
  })
}

/// A row of a failing call: the key of the call that fails, its status, and the calls that
/// stop or start a container up to it.
type Failure {
  Failure(name: String, key: String, status: Int, calls: List(String))
}

pub fn control_sh_holds_the_update_lock_for_the_whole_plan_and_releases_it_after_success_or_a_failed_call_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let stop_server = "podman stop --time 60 " <> server
  let stop_database = "podman stop --time 60 " <> database
  let start_database = "podman start " <> database
  // The longest plan: the server stops, the database stops and starts, the server starts.
  let action = "database-restart"
  // A run whose process id the test knows: the shell writes its own id and becomes the
  // script, which keeps the id, so the lock's owner file is compared with the script's.
  let run_with_id = fn(scene: Scene) {
    let id_file = scene.folder <> "/control.id"
    let ran =
      support.run_shell(
        scene:,
        commands: "echo $$ >'"
          <> id_file
          <> "'; exec bash "
          <> script
          <> " "
          <> action,
        extra: quick,
      )
    let assert Ok(id) = simplifile.read(id_file)
    #(ran, string.trim(id))
  }
  let assert_lock_held_by = fn(scene: Scene, id: String, name: String) {
    let calls = support.calls_with_update_lock_owner(scene)
    assert calls != [] as { name <> ": the script asked podman" }
    list.each(calls, fn(call) {
      assert call.1 == id
        as {
          name
          <> ": the lock's owner was "
          <> call.1
          <> ", not control.sh ("
          <> id
          <> "), at "
          <> call.0
        }
    })
    assert list.all(support.calls_with_update_lock(scene), fn(call) { call.1 })
      as { name <> ": a call came outside the lock" }
    assert support.update_lock_stands(scene) == False
      as { name <> ": the lock was left" }
  }
  // Success: every call stands under the lock the script owns, and the lock is gone after.
  {
    use scene <- support.with_scene
    plant_plan(scene, server_runs: True, database_stopped: True)
    let #(ran, id) = run_with_id(scene)
    assert ran.status == 0 as { "it ended with " <> ran.output }
    assert list.length(changes(scene)) == 4
      as string.join(support.calls(scene), "; ")
    assert_lock_held_by(scene, id, "a plan that ends well")
  }
  // A failing call ends the plan, and its status is the script's.
  let failures = [
    Failure("the first call fails", support.stop(server), 125, [stop_server]),
    Failure("a later call fails", support.start(database), 7, [
      stop_server,
      stop_database,
      start_database,
    ]),
  ]
  list.each(failures, fn(failure) {
    use scene <- support.with_scene
    plant_plan(scene, server_runs: True, database_stopped: True)
    support.plant(
      scene:,
      key: failure.key,
      answer: Answer(..support.quiet, exits: [failure.status]),
    )
    let #(ran, id) = run_with_id(scene)
    assert ran.status == failure.status
      as {
        failure.name
        <> ": it ended with "
        <> int.to_string(ran.status)
        <> ": "
        <> ran.output
      }
    assert changes(scene) == failure.calls
      as { failure.name <> ": " <> string.join(support.calls(scene), "; ") }
    assert_lock_held_by(scene, id, failure.name)
  })
}

pub fn control_sh_refuses_while_an_update_holds_the_lock_and_runs_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  list.each(actions, fn(action) {
    use scene <- support.with_scene
    plant_plan(scene, server_runs: True, database_stopped: True)
    let owner = support.os_pid()
    support.plant_update_lock(scene:, owner: Some(owner))
    let before = support.snapshot(path: support.update_lock_path(scene))
    let ran = run(scene, action)
    assert ran.status == 3
      as {
        action
        <> ": it ended with "
        <> int.to_string(ran.status)
        <> ": "
        <> ran.output
      }
    // The reason is the last line, for a page that shows it.
    assert string.contains(
      support.last_line(ran),
      "an update or a command holds the lock (process "
        <> int.to_string(owner)
        <> ")",
    )
      as { action <> ": the last line is " <> support.last_line(ran) }
    assert support.calls(scene) == []
      as { action <> ": " <> string.join(support.calls(scene), "; ") }
    assert !support.is_held(scene) as { action <> ": it wrote the hold" }
    // The other run's lock is as it was.
    assert support.snapshot(path: support.update_lock_path(scene)) == before
      as { action <> ": the other run's lock changed" }
  })
}

/// A lock lent to the script by its caller is not the script's to use: the environment names
/// the live owner of the updater's lock, and that owner is the script's parent, yet the script
/// refuses like any other command and leaves the other run's lock (its exit trap would remove
/// it otherwise). Only the script's own `unset` of the value stands between the two here.
pub fn control_sh_refuses_a_lock_its_caller_lent_it_and_leaves_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  list.each(actions, fn(action) {
    use scene <- support.with_scene
    plant_plan(scene, server_runs: True, database_stopped: True)
    let owner = support.caller_pid()
    support.plant_update_lock(scene:, owner: Some(owner))
    let before = support.snapshot(path: support.update_lock_path(scene))
    let ran =
      support.run_script_with(scene:, script:, arguments: [action], extra: [
        #("GENESIS_PLAY_LOCK_OWNER", int.to_string(owner)),
        ..quick
      ])
    assert ran.status == 3
      as { action <> ": it ended with " <> int.to_string(ran.status) }
    assert support.calls(scene) == []
      as { action <> ": " <> string.join(support.calls(scene), "; ") }
    assert support.snapshot(path: support.update_lock_path(scene)) == before
      as { action <> ": the other run's lock changed" }
  })
}

pub fn control_sh_refuses_while_a_live_session_holds_its_lock_and_runs_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  list.each(actions, fn(action) {
    use scene <- support.with_scene
    plant_plan(scene, server_runs: True, database_stopped: True)
    support.plant_live_lock(scene:, record: None)
    let ran = run(scene, action)
    assert ran.status == 3
      as {
        action
        <> ": it ended with "
        <> int.to_string(ran.status)
        <> ": "
        <> ran.output
      }
    assert string.contains(
      support.last_line(ran),
      "a live session holds " <> scene.home <> "/live.lock",
    )
      as { action <> ": the last line is " <> support.last_line(ran) }
    assert support.calls(scene) == []
      as { action <> ": " <> string.join(support.calls(scene), "; ") }
    assert !support.is_held(scene) as { action <> ": it wrote the hold" }
    // The script's own lock is released, and the live lock is not touched.
    assert support.update_lock_stands(scene) == False
      as { action <> ": the update lock was left" }
    assert simplifile.is_directory(support.live_lock_path(scene)) == Ok(True)
      as { action <> ": the live lock was removed" }
  })
}

pub fn control_sh_takes_over_a_lock_whose_owner_is_gone_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  plant_plan(scene, server_runs: True, database_stopped: False)
  let gone = support.ended_pid()
  support.plant_update_lock(scene:, owner: Some(gone))
  let ran = run(scene, "server-stop")
  assert ran.status == 0 as { "it ended with " <> ran.output }
  assert changes(scene) == ["podman stop --time 60 " <> server]
    as string.join(support.calls(scene), "; ")
  // The calls stood under a lock of the script's own, not the dead owner's.
  let calls = support.calls_with_update_lock_owner(scene)
  assert calls != [] as "the script asked podman"
  assert list.all(calls, fn(call) {
    call.1 != int.to_string(gone) && call.1 != "none"
  })
    as { "a call stood under the old lock: " <> string.inspect(calls) }
  assert support.update_lock_stands(scene) == False as "the lock was left"
  assert simplifile.is_directory(support.update_lock_path(scene) <> ".takeover")
    == Ok(False)
    as "the takeover folder was left"
}

/// A caller that has gone must not cut the plan short. The scripts the plan calls write a
/// progress line (`stop.sh` prints "stopped", `start.sh` prints "started"), and a write to a
/// stream its reader closed ends each of them at that line. A page's worker ends when its
/// dashboard restarts, and its port closes with it. Here the caller's output and error streams
/// are closed before the script starts, so the first line any call writes would fail.
pub fn control_sh_runs_its_whole_plan_when_its_caller_has_closed_its_output_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  plant_plan(scene, server_runs: True, database_stopped: True)
  let ran =
    support.run_shell(
      scene:,
      commands: "exec bash " <> script <> " database-restart >&- 2>&-",
      extra: quick,
    )
  assert ran.status == 0 as { "it ended with " <> ran.output }
  assert changes(scene)
    == [
      "podman stop --time 60 " <> server,
      "podman stop --time 60 " <> database,
      "podman start " <> database,
      "podman start " <> server,
    ]
    as string.join(support.calls(scene), "; ")
  assert support.update_lock_stands(scene) == False as "the lock was left"
}

/// A plan that fails gives its caller the last line the failing call wrote, as the last line
/// of the script's own output, and keeps the whole output in `control.log` of the play
/// service's state folder. A plan that ends well prints nothing.
pub fn control_sh_gives_its_caller_the_last_line_of_a_failed_call_and_keeps_the_rest_in_its_log_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  {
    use scene <- support.with_scene
    plant_plan(scene, server_runs: True, database_stopped: True)
    support.plant(
      scene:,
      key: support.stop(server),
      answer: Answer(exits: [125], output: "", error: "podman: no such thing"),
    )
    let ran = run(scene, "server-stop")
    assert ran.status == 125 as { "it ended with " <> ran.output }
    assert support.last_line(ran) == "podman: no such thing"
      as { "the last line is " <> support.last_line(ran) }
    let assert Ok(log) =
      simplifile.read(scene.home <> "/play-service/control.log")
    assert string.contains(log, "podman: no such thing")
      as { "the log holds " <> log }
  }
  {
    use scene <- support.with_scene
    plant_plan(scene, server_runs: True, database_stopped: True)
    let ran = run(scene, "server-stop")
    assert ran.status == 0 as { "it ended with " <> ran.output }
    assert ran.output == ""
      as { "a plan that ended well printed " <> ran.output }
    let assert Ok(log) =
      simplifile.read(scene.home <> "/play-service/control.log")
    assert string.contains(log, "stopped") as { "the log holds " <> log }
  }
}
