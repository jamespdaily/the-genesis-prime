//// `scripts/workflow/play_service/database.sh`: stops and starts the play database alone,
//// run under `/bin/bash` against the fake `podman` (`play_service_support`): no test stops
//// anything real. Expected values are the script's own contract (its header), `update.sh`'s
//// rule that a stopped database is started again unless the service is held, and the rule
//// of `start.sh` that the database is up before the server starts.

import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import scripts/workflow/play_service/play_service_support.{type Scene, Answer} as support
import tools/owned_test
import unitest

const server = support.server_container

const database = support.database_container

const script = "scripts/workflow/play_service/database.sh"

/// Runs `database.sh` with these arguments; a database that does not accept at
/// once is asked again with no pause.
fn run(scene: Scene, arguments: List(String)) -> support.Ran {
  support.run_script_with(scene:, script:, arguments:, extra: [
    #("GENESIS_PLAY_POLL_SECONDS", "0"),
  ])
}

/// The calls that stop a container, whichever it is.
fn stops(scene: Scene) -> List(String) {
  list.filter(support.calls(scene), string.starts_with(_, "podman stop"))
}

/// A row of the stop: the containers' statuses, and the line the script prints.
type Stop {
  Stop(
    name: String,
    database_status: String,
    server_status: String,
    prints: String,
    stop_calls: List(String),
  )
}

pub fn database_sh_stop_writes_the_hold_first_then_stops_the_database_with_the_sixty_second_wait_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    Stop("the database runs", "running", "exited", "stopped", [
      "podman stop --time 60 " <> database,
    ]),
    Stop("the database has exited", "exited", "exited", "not running", []),
    Stop("the database does not exist", "missing", "exited", "not running", []),
    Stop(
      "the database runs and the server container was never made",
      "running",
      "missing",
      "stopped",
      ["podman stop --time 60 " <> database],
    ),
  ]
  list.each(rows, fn(row) {
    use scene <- support.with_scene
    plant_status(scene, server, row.server_status)
    plant_status(scene, database, row.database_status)
    support.plant(scene:, key: support.stop(database), answer: support.quiet)
    let ran = run(scene, ["stop"])
    assert ran.status == 0 as { row.name <> ": " <> ran.output }
    assert string.trim(ran.output) == row.prints
      as { row.name <> ": it prints " <> ran.output }
    assert stops(scene) == row.stop_calls
      as { row.name <> ": " <> string.join(support.calls(scene), "; ") }
    // The hold stands from the first call on, so the updater cannot start the database
    // again between the check and the stop (update.sh starts a stopped one unless held).
    assert support.is_held(scene) as { row.name <> ": the hold is written" }
    let calls = support.calls_with_hold(scene)
    assert calls != [] as { row.name <> ": the script asked podman" }
    assert list.all(calls, fn(call) { call.1 })
      as {
        row.name <> ": a call came before the hold: " <> string.inspect(calls)
      }
    // The updater's lock stands from the first call to the last, so an update run that began
    // before the hold cannot start the database again or replace the server meanwhile; it
    // is released when the script ends.
    let locked = support.calls_with_update_lock(scene)
    assert list.all(locked, fn(call) { call.1 })
      as {
        row.name
        <> ": a call came outside the updater's lock: "
        <> string.inspect(locked)
      }
    assert support.update_lock_stands(scene) == False
      as { row.name <> ": the updater's lock was left" }
  })
}

/// A row of a refusal: how it is asked, what the containers and locks are, whether the
/// hold stood before, the words it says, and whether the updater's lock stands after it
/// (only a lock another process holds does: the script takes its own and releases it).
type Refusal {
  Refusal(
    name: String,
    arguments: List(String),
    plant: fn(Scene) -> Nil,
    held_before: Bool,
    words: String,
    lock_stands: Bool,
  )
}

pub fn database_sh_stop_refuses_while_the_server_container_runs_and_stops_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let database_runs = fn(scene) {
    plant_status(scene, database, "running")
    support.plant(scene:, key: support.stop(database), answer: support.quiet)
  }
  let server_is = fn(status) {
    fn(scene) {
      database_runs(scene)
      plant_status(scene, server, status)
    }
  }
  let rows = [
    Refusal(
      "the server container runs",
      ["stop"],
      server_is("running"),
      False,
      "the server container is running",
      False,
    ),
    Refusal(
      "the server container runs and the hold stood before",
      ["stop"],
      server_is("running"),
      True,
      "the server container is running",
      False,
    ),
    Refusal(
      "the server container is stopping",
      ["stop"],
      server_is("stopping"),
      False,
      "the server container is stopping",
      False,
    ),
    Refusal(
      "podman cannot say whether the server container exists",
      ["stop"],
      fn(scene) {
        database_runs(scene)
        support.plant(
          scene:,
          key: support.exists(server),
          answer: Answer(..support.quiet, exits: [125]),
        )
      },
      False,
      "could not say whether the server container runs",
      False,
    ),
    Refusal(
      "the database container is stopping",
      ["stop"],
      fn(scene) {
        plant_status(scene, server, "exited")
        plant_status(scene, database, "stopping")
      },
      False,
      "the database container is stopping",
      False,
    ),
    // A live run (session.sh) stops the server container and runs its own server against a
    // database in this container, so the server being at rest is no sign it is unused.
    Refusal(
      "a live session holds the live lock while the server container has exited",
      ["stop"],
      fn(scene) {
        server_is("exited")(scene)
        support.plant_live_lock(scene:, record: None)
      },
      False,
      "a live session holds",
      False,
    ),
    Refusal(
      "the live lock is held and the hold stood before",
      ["stop"],
      fn(scene) {
        server_is("exited")(scene)
        support.plant_live_lock(scene:, record: None)
      },
      True,
      "a live session holds",
      False,
    ),
    // An update run that began before the hold was written, or another stop, holds the
    // updater's lock: this one stops nothing and writes no hold, so it cannot drop the hold
    // the other relies on.
    Refusal(
      "an update run or another stop holds the updater's lock",
      ["stop"],
      fn(scene) {
        server_is("exited")(scene)
        support.plant_update_lock(scene:, owner: Some(support.os_pid()))
      },
      False,
      "an update or another stop runs",
      True,
    ),
    Refusal(
      "a word the script does not know",
      ["restart"],
      database_runs,
      False,
      "usage: database.sh stop|start",
      False,
    ),
  ]
  list.each(rows, fn(row) {
    use scene <- support.with_scene
    row.plant(scene)
    case row.held_before {
      True -> support.plant_hold(scene)
      False -> Nil
    }
    let ran = run(scene, row.arguments)
    assert ran.status != 0 as { row.name <> ": it ended well: " <> ran.output }
    assert string.contains(ran.output, row.words)
      as { row.name <> ": it says " <> ran.output }
    assert stops(scene) == []
      as { row.name <> ": " <> string.join(support.calls(scene), "; ") }
    // A refusal changes nothing: the hold stands as it did.
    assert support.is_held(scene) == row.held_before
      as { row.name <> ": the hold is as it was" }
    assert support.update_lock_stands(scene) == row.lock_stands
      as { row.name <> ": the updater's lock is as it should be" }
  })
}

/// A lock lent by an environment value alone is not lent: the value names the live owner of
/// the updater's lock, but the owner is not this script's parent, so the script refuses and
/// leaves the other run's lock as it was, and nothing is stopped.
pub fn database_sh_stop_refuses_a_lent_lock_whose_owner_is_not_its_parent_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  plant_status(scene, server, "exited")
  plant_status(scene, database, "running")
  support.plant(scene:, key: support.stop(database), answer: support.quiet)
  // The test VM is alive and is not the parent of a script it runs.
  let owner = support.os_pid()
  assert owner != support.caller_pid() as "the VM is the scripts' parent"
  support.plant_update_lock(scene:, owner: Some(owner))
  let before = support.snapshot(path: support.update_lock_path(scene))
  let ran =
    support.run_script_with(scene:, script:, arguments: ["stop"], extra: [
      #("GENESIS_PLAY_POLL_SECONDS", "0"),
      #("GENESIS_PLAY_LOCK_OWNER", int.to_string(owner)),
    ])
  assert ran.status != 0 as { "it ended well: " <> ran.output }
  assert string.contains(ran.output, "an update or another stop runs")
    as { "it says " <> ran.output }
  assert stops(scene) == [] as string.join(support.calls(scene), "; ")
  assert !support.is_held(scene) as "it wrote the hold"
  assert support.snapshot(path: support.update_lock_path(scene)) == before
    as "the other run's lock changed"
}

/// A database that podman cannot stop (it ends with a status): the script says so with the
/// status and leaves the hold as it was, whether or not one stood. It prints no word, so a
/// caller that reads "stopped" never reads it for a database that may run.
pub fn database_sh_stop_that_podman_cannot_finish_says_so_and_leaves_the_hold_as_it_was_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  list.each([False, True], fn(held_before) {
    let name = case held_before {
      True -> "the hold stood before"
      False -> "no hold stood before"
    }
    use scene <- support.with_scene
    plant_status(scene, server, "exited")
    plant_status(scene, database, "running")
    support.plant(
      scene:,
      key: support.stop(database),
      answer: Answer(..support.quiet, exits: [125]),
    )
    case held_before {
      True -> support.plant_hold(scene)
      False -> Nil
    }
    let ran = run(scene, ["stop"])
    assert ran.status == 1 as { name <> ": " <> ran.output }
    assert string.contains(
      ran.output,
      "podman could not stop the database (status 125)",
    )
      as { name <> ": it says " <> ran.output }
    assert !string.contains(ran.output, "stopped")
      as { name <> ": it says stopped: " <> ran.output }
    assert stops(scene) == ["podman stop --time 60 " <> database]
      as { name <> ": " <> string.join(support.calls(scene), "; ") }
    assert support.is_held(scene) == held_before
      as { name <> ": the hold is as it was" }
    assert support.update_lock_stands(scene) == False
      as { name <> ": the updater's lock was left" }
  })
}

pub fn database_sh_start_starts_the_container_waits_for_the_database_and_leaves_the_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  support.plant_environment(scene)
  support.plant_hold(scene)
  support.plant(scene:, key: "network.exists", answer: support.quiet)
  plant_status(scene, database, "exited")
  support.plant(
    scene:,
    key: "running." <> database,
    answer: Answer(..support.quiet, output: "false\n"),
  )
  support.plant(scene:, key: support.start(database), answer: support.quiet)
  // The database refuses the first ask and accepts the second.
  support.plant(
    scene:,
    key: support.ready,
    answer: Answer(..support.quiet, exits: [2, 0]),
  )
  let ran = run(scene, ["start"])
  assert ran.status == 0 as { ran.output }
  assert string.trim(ran.output) == "started" as { "it prints " <> ran.output }
  let calls = support.calls(scene)
  let asks =
    list.filter(calls, string.starts_with(_, "podman exec " <> database))
  assert list.length(asks) == 2
    as { "it asked until the database accepted: " <> string.join(calls, "; ") }
  assert list.take_while(calls, fn(call) {
      !string.starts_with(call, "podman exec")
    })
    |> list.contains("podman start " <> database)
    as {
      "the container was started before the first ask: "
      <> string.join(calls, "; ")
    }
  // Only the database starts: the server's start is the one that releases the hold.
  assert !list.contains(calls, "podman start " <> server)
    as { "the server was started: " <> string.join(calls, "; ") }
  assert stops(scene) == [] as "something was stopped"
  assert support.is_held(scene) as "the hold was released"
}

fn plant_status(scene: Scene, name: String, status: String) -> Nil {
  case status {
    "missing" ->
      support.plant(
        scene:,
        key: support.exists(name),
        answer: Answer(..support.quiet, exits: [1]),
      )
    word -> support.plant_status(scene:, name:, status: word)
  }
}
