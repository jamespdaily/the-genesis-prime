//// The dashboard's script runner. `run_to_end` is the runner of `control.sh`,
//// which must not be cut short: a signal to it frees the update lock while the
//// call it runs goes on. Expected values are that rule: the script runs for as
//// long as it needs, its status and its whole output come back, and the
//// runner sends it no signal.

import gleam/bit_array
import gleam/result
import simplifile
import tools/dashboard/script
import tools/dashboard_support
import tools/owned_test

/// The time the test gives `run_with`: long enough for the script's shell to
/// start and set its trap on a busy machine, and shorter than the script's run.
const deadline_ms = 800

/// A script that records that it started, prints a line, outlives `deadline_ms`
/// (sixteen waits of a tenth of a second, so a signal reaches its trap within
/// a tenth of a second), records any signal it is sent and exits 7. A signal
/// ends it with 9, so an end by signal and an end of its own differ.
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
  use home <- dashboard_support.with_home
  let path = home <> "/outlives.sh"
  let assert Ok(Nil) = simplifile.write(path, planted)
  let assert Ok(Nil) = simplifile.set_permissions_octal(path, 0o755)
  let environment = [#("GENESIS_HOME", home)]

  // The planted script is cut by a deadline shorter than its run, and a signal
  // reaches its trap: the premise of the test.
  let cut = script.run_with(path:, arguments: [], environment:, deadline_ms:)
  assert cut == Error(script.DeadlineReached(deadline_ms))
  assert simplifile.read(home <> "/signals") == Ok("signalled\n")
    as "run_with signals a script that outlives its deadline"
  let assert Ok(Nil) = simplifile.delete(home <> "/signals")

  // `run_to_end` has no deadline: it waits for the script's own end, hands over
  // its status and its whole output, and signals nothing.
  let assert Ok(finished) =
    script.run_to_end(path:, arguments: [], environment:)
  assert finished.status == 7
  assert bit_array.to_string(finished.output) == Ok("before\nafter\n")
  assert result.is_error(simplifile.read(home <> "/signals"))
    as "run_to_end sent the script a signal"
  assert simplifile.read(home <> "/started") == Ok("started\n")
}
