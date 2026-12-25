//// The dashboard's script runner. `run_to_end` is the runner of `control.sh`,
//// which must not be cut short: a signal to it frees the update lock while the
//// call it runs goes on. Expected values are that rule: the script runs for as
//// long as it needs, its status and its whole output come back, and the
//// runner sends it no signal.
////
//// `run_with` is the runner of the dashboard's pollers, which need an answer by
//// a time: its deadline is absolute for the collection and for the cleanup, so
//// a script that prints without stopping, ignores the end signal or leaves a
//// child holding its output open is ended and gone, or left to its own, by the
//// end of the two waits that follow the deadline. The planted scripts name
//// those cases; none of the tests below asserts a time, because a machine that
//// runs slower must not fail them: the test's own deadline (`owned_test.run`)
//// warns when a run hangs, and a script that must be killed also ends itself
//// after a bound, so a runner that never kills it ends the test with the
//// proof that it did not.

import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import scripts/workflow/play_service/play_service_support as support
import shellout
import simplifile
import tools/dashboard/script
import tools/dashboard_support
import tools/owned_test
import unitest

/// A script that records that it started, prints a line, runs for sixteen waits
/// of a tenth of a second, records any signal it is sent and exits 7. A signal
/// ends it with 9 (or, before its trap is set, with 143), so an end by signal
/// and an end of its own differ.
const planted =
  "#!/bin/bash
trap 'echo signalled >> \"$GENESIS_HOME/signals\"; exit 9' TERM INT HUP
echo started > \"$GENESIS_HOME/started\"
echo before
for wait in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do sleep 0.1; done
echo after
exit 7
"

pub fn run_to_end_waits_for_a_script_that_outlives_every_run_with_deadline_and_signals_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use home <- dashboard_support.with_home
  let path = home <> "/outlives.sh"
  let assert Ok(Nil) = simplifile.write(path, planted)
  let assert Ok(Nil) = simplifile.set_permissions_octal(path, 0o755)
  let environment = [#("GENESIS_HOME", home)]

  // `run_to_end` has no deadline: it waits for the script's own end, hands over
  // its status and its whole output, and signals nothing: a signal would end the
  // script with another status and cut its output.
  let assert Ok(finished) =
    script.run_to_end(path:, arguments: [], environment:)
  assert finished.status == 7
  assert bit_array.to_string(finished.output) == Ok("before\nafter\n")
  assert result.is_error(simplifile.read(home <> "/signals"))
    as "run_to_end sent the script a signal"
  assert simplifile.read(home <> "/started") == Ok("started\n")
}

/// The deadline of the planted scripts that never stop. It is short beside the
/// two end waits. No test reads a file the script writes to learn that it ran:
/// on a loaded machine the deadline can pass before the first line of the script
/// (a 300 ms deadline did, load average 16.8), so "the script is gone" is asked
/// of the operating system by the script's planted path (`running_from`).
const deadline_ms = 2000

/// The line the printing scripts print without stopping.
const line = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"

/// A script that obeys the end signal and prints without stopping.
const printing = "#!/bin/bash
while :; do echo " <> line <> "; done
"

/// A script that ignores the end signal and prints without stopping: only KILL
/// ends it. It ends itself after twenty seconds and says so, so a runner that
/// never sends KILL ends the test with that proof instead of never.
const ignoring = "#!/bin/bash
trap '' TERM
while [ \"$SECONDS\" -lt 20 ]; do echo " <> line <> "; done
echo ended > \"$GENESIS_HOME/ended-by-itself\"
"

/// A script that prints nothing, starts a child that holds its output open for
/// five minutes, and waits for it.
const parent_of_a_sleeper =
  "#!/bin/bash
sleep 300 &
echo $! > \"$GENESIS_HOME/child\"
wait
"

/// Plants the script `name` under the home as an executable, and gives its
/// path.
fn plant_script(
  home home: String,
  name name: String,
  text text: String,
) -> String {
  let path = home <> "/" <> name
  support.write_executable(path, text)
  path
}

/// The ids of the processes whose command line holds the planted script's
/// path, as `pgrep -f` finds them (it never lists itself); none when no process
/// does. The path is unique to the test's home, and the script need write
/// nothing for this to answer, however late it starts.
fn running_from(path path: String) -> List(Int) {
  case shellout.command(run: "pgrep", with: ["-f", path], in: ".", opt: []) {
    Ok(output) ->
      string.split(string.trim(output), "\n") |> list.filter_map(int.parse)
    // `pgrep` exits with 1 when no process matches.
    Error(#(1, _)) -> []
    Error(#(status, text)) ->
      panic as { "pgrep exited with " <> int.to_string(status) <> ": " <> text }
  }
}

/// Ends the child a planted script recorded in the file `child` of the home, if
/// the script got far enough to record it. A script ended before that line has
/// started no child.
fn end_recorded_child(home home: String) -> Nil {
  case simplifile.read(home <> "/child") {
    Ok(text) -> {
      let assert Ok(pid) = int.parse(string.trim(text))
        as "the child's process id"
      support.end_process(pid:)
    }
    Error(simplifile.Enoent) -> Nil
    Error(error) ->
      panic as {
        "the file child could not be read: " <> simplifile.describe_error(error)
      }
  }
}

pub fn run_with_ends_a_script_that_prints_without_stopping_at_its_deadline_and_returns_deadline_reached_with_no_text_and_the_script_gone_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use home <- dashboard_support.with_home
  let path = plant_script(home:, name: "printing.sh", text: printing)

  let result =
    script.run_with(
      path:,
      arguments: [],
      environment: [#("GENESIS_HOME", home)],
      deadline_ms:,
    )

  // The deadline gives no text and no status, whatever the script printed
  // before it, and the script's process is gone when the call returns.
  assert result == Error(script.DeadlineReached(deadline_ms:))
  assert running_from(path:) == []
    as "the script is still running after run_with returned"
}

pub fn run_with_kills_a_script_that_ignores_the_end_signal_and_keeps_printing_within_the_two_end_waits_after_the_deadline_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use home <- dashboard_support.with_home
  let path = plant_script(home:, name: "ignoring.sh", text: ignoring)

  let result =
    script.run_with(
      path:,
      arguments: [],
      environment: [#("GENESIS_HOME", home)],
      deadline_ms:,
    )

  // TERM is ignored and the output never stops, so only the KILL that follows
  // the first wait, counted from the deadline, ends the script. A script that
  // ended itself (after its twenty seconds) was never killed.
  assert result == Error(script.DeadlineReached(deadline_ms:))
  assert result.is_error(simplifile.read(home <> "/ended-by-itself"))
    as "the script ended by itself: the runner never killed it"
  assert running_from(path:) == []
    as "the script is still running after run_with returned"
}

pub fn run_with_returns_deadline_reached_when_a_child_of_the_script_keeps_the_output_open_after_the_script_is_ended_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use home <- dashboard_support.with_home
  let path = plant_script(home:, name: "parent.sh", text: parent_of_a_sleeper)

  let result =
    script.run_with(
      path:,
      arguments: [],
      environment: [#("GENESIS_HOME", home)],
      deadline_ms:,
    )

  // A child of the script is the script's to end (the doc of `script`), so the
  // test ends its own, before it asserts, so that a failure leaves none behind.
  end_recorded_child(home:)

  // The child holds the output open, so the port reports no end of the
  // script's process: the call still returns after the two waits counted from
  // the deadline.
  assert result == Error(script.DeadlineReached(deadline_ms:))
  assert running_from(path:) == []
    as "the script itself is still running after run_with returned"
}

/// A line of the whole output the finishing script prints; 64 bytes each.
fn full_line(number: Int) -> String {
  "row "
  <> string.pad_start(int.to_string(number), 5, "0")
  <> " "
  <> string.repeat("x", 53)
  <> "\n"
}

pub fn run_with_hands_over_the_status_and_the_whole_output_of_a_script_that_ends_before_its_deadline_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use home <- dashboard_support.with_home

  // The size of the coverage tool's second measured output: 184,191 bytes.
  // 2,877 lines of 64 bytes, one of 42, and the line on standard error that
  // closes the output (21 bytes).
  let standard_out =
    string.concat(
      list.index_map(list.repeat(Nil, 2877), fn(_, index) {
        full_line(index + 1)
      }),
    )
    <> "row 02878 "
    <> string.repeat("x", 31)
    <> "\n"
  let standard_error = "standard error: done\n"
  let expected = standard_out <> standard_error
  assert bit_array.byte_size(bit_array.from_string(expected)) == 184_191
  let assert Ok(Nil) = simplifile.write(home <> "/payload", standard_out)
  let path =
    plant_script(
      home:,
      name: "finishing.sh",
      text: "#!/bin/bash
cat \"$GENESIS_HOME/payload\"
echo \"standard error: done\" >&2
exit 3
",
    )

  let assert Ok(finished) =
    script.run_with(
      path:,
      arguments: [],
      environment: [#("GENESIS_HOME", home)],
      deadline_ms: 60_000,
    )

  // The status, and every byte in order with the standard error merged where
  // the script wrote it. The comparison is made before the assertion, so a
  // failure does not print 184,191 bytes twice.
  assert finished.status == 3
  assert bit_array.byte_size(finished.output) == 184_191
  let whole = finished.output == bit_array.from_string(expected)
  assert whole as "the output is not the script's whole output in order"
}
