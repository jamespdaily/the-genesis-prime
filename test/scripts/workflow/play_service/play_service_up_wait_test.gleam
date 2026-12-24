//// How long a deploy waits for the server's ready line (`wait_up` of
//// `scripts/workflow/play_service/lib.sh`), by the clock and not by a count of asks.
//// The shell's clock is driven: `sleep` and `server_ready` are shell functions that
//// advance a fake clock, so no test waits or times anything. `server_failure` is
//// the real one over a planted container; `SECONDS` is a plain variable the fake
//// sets, so a read of it cannot drift by a real second.
////
//// Expected values: the latest measured start of the server took 306 s (container
//// of 206407ee started 21:34:12.69, its ready line at 21:39:18, `podman logs
//// --timestamps`, 2026-12-03), and the starts of one day took 93 to 339 s on the
//// same code (the log's "replacing" to "came up" times of 2026-12-03), a spread
//// of 3.5 times. The limit is 900 s: 2.9 times the latest start.

import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import scripts/workflow/play_service/play_service_support.{type Scene} as support
import scripts/workflow/play_service/play_service_update_support as update
import simplifile
import tools/owned_test
import unitest

/// The latest measured start, in seconds (see the module's evidence).
const latest_start_seconds = 306

/// The limit the wait stops at, in seconds: 2.9 times the latest measured start.
const limit_seconds = 900

/// The seconds between asks of the rows that run to the limit: 10 s keeps their
/// real asks (a fake `podman` call each) to 90, where the default 1 s would be 900.
const long_poll = [#("GENESIS_PLAY_POLL_SECONDS", "10")]

/// The seconds between asks of the rows that wait for a late line: 18 s keeps
/// their real asks (a fake `podman` call each) to 17 and 34, where the default 1 s
/// would be 306 and 612. `wait_up` reports the seconds of the ask that saw the
/// line, so the latest measured start must be a whole number of these.
const late_line_poll_seconds = 18

/// The late-line poll as the settings the wait reads.
fn late_line_poll() -> List(#(String, String)) {
  [#("GENESIS_PLAY_POLL_SECONDS", int.to_string(late_line_poll_seconds))]
}

/// How many seconds a fake clock may pass the limit before the wait stops: one
/// sleep of 10 s and the asks of one round at 0.5 s each, with a second over.
const overshoot_seconds = 12

/// Plants a server container that is `status` (`STATUS EXITCODE RESTARTS`, as
/// `server_failure` reads it) and has not said its ready line.
fn plant_server(scene: Scene, status status: String) -> Nil {
  support.plant_container(
    scene:,
    name: support.server_container,
    status:,
    labels: update.old_revision <> " 192.0.2.1 true",
  )
  support.plant_container_log(
    scene:,
    name: support.server_container,
    text: "starting\n",
  )
}

/// `wait_up` run with a driven clock: the server says its ready line at the first
/// ask made at or after `ready_after` milliseconds, and each ask (the ready ask
/// and the failure ask) costs `ask` milliseconds of the fake clock besides the
/// sleep. It prints `code`, `clock_ms`, `up_seconds` and `up_failure`, one
/// `key=value` per line.
fn driven_wait(
  scene scene: Scene,
  ready_after ready_after: Int,
  ask ask: Int,
  extra extra: List(#(String, String)),
) -> support.Ran {
  let ms = int.to_string
  support.run_library(
    scene:,
    commands: string.join(
      [
        "unset SECONDS; SECONDS=0; clock_ms=0; cost=\"$FAKE_DIR/failure_cost\"; : >\"$cost\"",
        "tick() { clock_ms=$((clock_ms + $1)); SECONDS=$((clock_ms / 1000)); }",
        "sleep() { tick $(($1 * 1000)); }",
        "server_ready() { local asked; asked=$(wc -l <\"$cost\"); : >\"$cost\"; tick $(("
          <> ms(ask)
          <> " + asked * "
          <> ms(ask)
          <> ")); [ \"$clock_ms\" -ge "
          <> ms(ready_after)
          <> " ]; }",
        "eval \"real_$(declare -f server_failure)\"",
        "server_failure() { echo >>\"$cost\"; real_server_failure; }",
        "code=0; wait_up || code=$?",
        "echo \"code=$code\"; echo \"clock_ms=$clock_ms\"; echo \"up_seconds=${up_seconds:-}\"; echo \"up_failure=$up_failure\"",
      ],
      "; ",
    ),
    extra:,
  )
}

fn field(ran: support.Ran, key: String) -> String {
  let assert Ok(value) = dict.get(support.report(ran:), key)
    as { "the run prints " <> key <> ": " <> ran.output }
  value
}

fn number(ran: support.Ran, key: String) -> Int {
  let assert Ok(n) = int.parse(field(ran, key))
    as { key <> " is a number: " <> ran.output }
  n
}

/// Rows of the stated margin: a start that says its line after the latest measured
/// start, and after twice that, is waited for with the default limit.
pub fn a_start_that_says_its_ready_line_within_the_stated_margin_is_waited_for_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #("the latest measured start", latest_start_seconds),
    #("twice the latest measured start", 2 * latest_start_seconds),
  ]
  list.each(rows, fn(row) {
    let #(name, seconds) = row
    use scene <- support.with_scene
    plant_server(scene, status: "running 0 0")
    let ran =
      driven_wait(
        scene:,
        ready_after: seconds * 1000,
        ask: 0,
        extra: late_line_poll(),
      )
    assert number(ran, "code") == 0 as { name <> ": " <> ran.output }
    assert number(ran, "up_seconds") == seconds
      as { name <> ": " <> ran.output }
  })
}

/// The late-line rows poll at a divisor of the latest measured start: a poll that
/// does not divide it would see the line later than it was said, and the rows'
/// `up_seconds` would differ from their seconds. A new measured start, or a new
/// poll, that breaks this fails here and not in the rows.
pub fn the_poll_of_the_late_line_rows_divides_each_stated_start_test() -> Nil {
  use <- owned_test.run(60_000)
  assert latest_start_seconds % late_line_poll_seconds == 0
    as "the poll of the late-line rows divides the latest measured start"
  assert 2 * latest_start_seconds % late_line_poll_seconds == 0
    as "the poll of the late-line rows divides twice the latest measured start"
}

/// A start that never says its line fails at the limit, not before, and the limit
/// holds when each ask costs more (rows): asks cost 1.16 s idle and about 1.3 s
/// under load (measured by the investigator of the step), so a limit made of a
/// count of asks moves with the load; this one does not.
pub fn a_start_that_never_says_its_ready_line_fails_at_the_limit_whatever_an_ask_costs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #("asks that cost nothing but the sleep", 0),
    #("asks that cost 0.5 s each", 500),
  ]
  list.each(rows, fn(row) {
    let #(name, ask) = row
    use scene <- support.with_scene
    plant_server(scene, status: "running 0 0")
    let ran =
      driven_wait(scene:, ready_after: 999_999_999, ask:, extra: long_poll)
    let story = name <> ": " <> ran.output
    assert number(ran, "code") == 1 as story
    let clock = number(ran, "clock_ms") / 1000
    assert clock >= limit_seconds as story
    assert clock <= limit_seconds + overshoot_seconds as story
    assert string.contains(
      field(ran, "up_failure"),
      "no ready line in " <> int.to_string(limit_seconds) <> " s",
    )
      as story
  })
}

/// A container that crashed fails at the first ask, whatever the limit (rows): the
/// failure names its state, exit code and restarts. Exit 137 and one restart are
/// the two crashes of the log of 2026-12-03 (the container killed at its memory
/// limit; the server restarted by its supervisor).
pub fn a_container_that_crashed_fails_at_the_first_ask_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #("exited with 137", "exited 137 0", "state exited, exit code 137"),
    #(
      "restarted once",
      "running 0 1",
      "state running, exit code 0, restarted 1",
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, status, words) = row
    use scene <- support.with_scene
    plant_server(scene, status:)
    let ran =
      driven_wait(scene:, ready_after: 999_999_999, ask: 0, extra: [
        #("GENESIS_PLAY_UP_SECONDS", "1000000"),
      ])
    let story = name <> ": " <> ran.output
    assert number(ran, "code") == 1 as story
    assert number(ran, "clock_ms") == 0 as story
    assert string.contains(field(ran, "up_failure"), words) as story
    assert !string.contains(field(ran, "up_failure"), "its last lines") as story
  })
}

/// The old asks variable no longer sets the limit: set to 1 it does not end the
/// wait at the first ask, and no script of the folder reads it, so it cannot
/// silently do nothing.
pub fn the_asks_variable_no_longer_sets_the_limit_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  plant_server(scene, status: "running 0 0")
  let ran =
    driven_wait(scene:, ready_after: 999_999_999, ask: 0, extra: [
      #("GENESIS_PLAY_UP_ATTEMPTS", "1"),
      ..long_poll
    ])
  assert number(ran, "clock_ms") / 1000 >= limit_seconds as ran.output
  let folder = "scripts/workflow/play_service"
  let assert Ok(names) = simplifile.read_directory(folder)
  list.each(names, fn(name) {
    let assert Ok(text) = simplifile.read(folder <> "/" <> name)
    assert !string.contains(text, "GENESIS_PLAY_UP_ATTEMPTS")
      as { name <> " names the old variable" }
  })
}

/// The log is the margin's later evidence: the line of a start that came up holds
/// the seconds waited, and the line of one that did not holds the limit in seconds.
pub fn the_log_holds_the_seconds_waited_and_the_limit_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  // A start that never says its line: the library's log line holds the limit.
  {
    use scene <- support.with_scene
    plant_server(scene, status: "running 0 0")
    let ran =
      driven_wait(scene:, ready_after: 999_999_999, ask: 0, extra: long_poll)
    assert string.contains(
      support.log_of(scene),
      support.server_container
        <> " said no ready line in "
        <> int.to_string(limit_seconds)
        <> " s",
    )
      as { support.log_of(scene) <> ran.output }
  }
  // A deploy that comes up: the updater's line holds the seconds waited.
  {
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    let commit =
      update.push_commit(
        scene:,
        files: update.commit_files(folder: "tools/play", edits: [
          update.moved_entrypoint,
        ]),
      )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert ran.status == 0 as story
    let assert Ok(#(_, after)) =
      string.split_once(support.log_of(scene), commit <> " came up after ")
      as story
    let assert Ok(#(seconds, _)) = string.split_once(after, " s\n") as story
    assert result.is_ok(int.parse(seconds)) as story
  }
}
