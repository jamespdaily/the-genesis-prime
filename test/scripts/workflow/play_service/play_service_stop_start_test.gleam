//// `scripts/workflow/play_service/stop.sh` and `start.sh`, which a stop or start of the
//// play server by hand runs: pinned as they are, because `database.sh` and the dashboard's
//// buttons rely on them. Run under `/bin/bash` against the fake `podman` and `lsof`
//// (`play_service_support`): no test stops anything real. Expected values are the scripts'
//// own contracts (their headers) and the order the fake tools record.

import gleam/list
import gleam/string
import scripts/workflow/play_service/play_service_support.{Answer} as support
import tools/owned_test
import unitest

const server = support.server_container

const database = support.database_container

const stop_script = "scripts/workflow/play_service/stop.sh"

const start_script = "scripts/workflow/play_service/start.sh"

/// A row of `stop.sh`: how it is asked, whether the server runs and a port is held after
/// its stop, and what it must do.
type Stop {
  Stop(
    name: String,
    arguments: List(String),
    server_runs: Bool,
    port_held: Bool,
    first_line: String,
    ends_well: Bool,
    stop_calls: List(String),
    held: Bool,
  )
}

pub fn stop_sh_with_the_hold_writes_it_before_it_looks_and_stops_the_server_with_the_sixty_second_wait_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let stop_call = ["podman stop --time 60 " <> server]
  let rows = [
    Stop(
      "the server runs",
      ["--hold"],
      True,
      False,
      "stopped",
      True,
      stop_call,
      True,
    ),
    Stop(
      "the server is stopped",
      ["--hold"],
      False,
      False,
      "not running",
      True,
      [],
      True,
    ),
    Stop(
      "a port is still held after the stop",
      ["--hold"],
      True,
      True,
      "stopped",
      False,
      stop_call,
      True,
    ),
    Stop(
      "the server runs and no hold is asked",
      [],
      True,
      False,
      "stopped",
      True,
      stop_call,
      False,
    ),
  ]
  list.each(rows, fn(row) {
    use scene <- support.with_scene
    support.plant(
      scene:,
      key: "running." <> server,
      answer: Answer(..support.quiet, output: case row.server_runs {
        True -> "true\n"
        False -> "false\n"
      }),
    )
    support.plant(scene:, key: support.stop(server), answer: support.quiet)
    // lsof finds a listener on a port (exit 0, a holder's line) or none (exit 1).
    support.plant(scene:, key: support.connections, answer: case row.port_held {
      True -> Answer(exits: [0], output: "gvproxy 4242 jimd\n", error: "")
      False -> Answer(..support.quiet, exits: [1])
    })
    let ran =
      support.run_script_with(
        scene:,
        script: stop_script,
        arguments: row.arguments,
        extra: [#("GENESIS_PORT_WAIT_SECONDS", "0")],
      )
    assert { ran.status == 0 } == row.ends_well
      as { row.name <> ": it ended " <> ran.output }
    // The word comes first: a failed port wait still says the container is stopped.
    assert string.starts_with(ran.output, row.first_line)
      as { row.name <> ": it prints " <> ran.output }
    assert list.filter(support.calls(scene), string.starts_with(
        _,
        "podman stop",
      ))
      == row.stop_calls
      as { row.name <> ": " <> string.join(support.calls(scene), "; ") }
    assert support.is_held(scene) == row.held
      as { row.name <> ": the hold " <> string.inspect(row.held) }
    // With the flag, the hold is written before the first look at the container.
    let calls = support.calls_with_hold(scene)
    assert calls != [] as { row.name <> ": the script asked podman" }
    assert list.all(calls, fn(call) { call.1 == row.held })
      as {
        row.name <> ": a call came before the hold: " <> string.inspect(calls)
      }
    assert string.contains(ran.output, "still held") == row.port_held
      as { row.name <> ": it names the port that is held: " <> ran.output }
  })
}

pub fn start_sh_releases_the_hold_and_starts_the_database_before_the_server_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  // A server container that exists: the database starts, is waited for, then the server starts.
  {
    use scene <- support.with_scene
    support.plant_environment(scene)
    support.plant_hold(scene)
    support.plant(scene:, key: "network.exists", answer: support.quiet)
    support.plant_status(scene:, name: server, status: "exited")
    support.plant_status(scene:, name: database, status: "exited")
    support.plant(
      scene:,
      key: "running." <> database,
      answer: Answer(..support.quiet, output: "false\n"),
    )
    support.plant(scene:, key: support.start(database), answer: support.quiet)
    support.plant(scene:, key: support.start(server), answer: support.quiet)
    support.plant(scene:, key: support.ready, answer: support.quiet)
    let ran =
      support.run_script(scene:, script: start_script, extra: [
        #("GENESIS_PLAY_POLL_SECONDS", "0"),
      ])
    assert ran.status == 0 as { ran.output }
    assert string.trim(ran.output) == "started"
      as { "it prints " <> ran.output }
    assert !support.is_held(scene) as "the hold was released"
    let calls = support.calls(scene)
    let database_start = "podman start " <> database
    let database_ask =
      "podman exec " <> database <> " pg_isready -q -U postgres -d genesis_play"
    let server_start = "podman start " <> server
    list.each([database_start, database_ask, server_start], fn(call) {
      assert list.contains(calls, call)
        as { "no call " <> call <> " in " <> string.join(calls, "; ") }
    })
    assert position(calls, database_start) < position(calls, database_ask)
      as { "the database is waited for: " <> string.join(calls, "; ") }
    assert position(calls, database_ask) < position(calls, server_start)
      as {
        "the server starts after the database accepts: "
        <> string.join(calls, "; ")
      }
    // The hold was gone when the first call was made.
    let calls = support.calls_with_hold(scene)
    assert list.all(calls, fn(call) { !call.1 })
      as { "a call came while the hold stood: " <> string.inspect(calls) }
  }

  // No server container: the hold is released all the same, and nothing starts.
  use scene <- support.with_scene
  support.plant_environment(scene)
  support.plant_hold(scene)
  support.plant(
    scene:,
    key: support.exists(server),
    answer: Answer(..support.quiet, exits: [1]),
  )
  let ran = support.run_script(scene:, script: start_script, extra: [])
  assert ran.status == 0 as { ran.output }
  assert string.trim(ran.output) == "not installed"
    as { "it prints " <> ran.output }
  assert !support.is_held(scene) as "the hold was released"
  assert !list.any(support.calls(scene), string.starts_with(_, "podman start"))
    as "something started"
}

/// How many calls come before the call `wanted`; the whole list's length when none is it.
fn position(calls: List(String), wanted: String) -> Int {
  list.length(list.take_while(calls, fn(call) { call != wanted }))
}
