//// Runs a script to its end, under a deadline (the dashboard's pollers) or with
//// none (its controls). The script's standard error is merged into its output (an
//// Erlang port has no separate stream), so a caller reads one stream and
//// tolerates lines it does not know.
////
//// ```text
//// caller ──run_with(path, arguments, environment, deadline)──► OS process (a port)
////        ◄── Finished(output, status) ─────────  ends by itself
////        ◄── DeadlineReached ──────────────────  ended by SIGTERM, then SIGKILL
////
//// caller ──run_to_end(path, arguments, environment)──► OS process (a port)
////        ◄── Finished(output, status) ─────────  ends by itself, however late
//// ```
////
//// - The script is executed as the file it is (its own interpreter line), so
////   a file that is missing or not executable is refused before anything runs.
//// - The arguments are handed to the program whole, one each, with no shell
////   between: a space, a quote or a leading dash in one stays in it.
//// - The deadline is absolute, counted from the start, for the collection and
////   the cleanup together: output that keeps coming gives no extra time and is
////   dropped once it has passed. The script's own process is ended with SIGTERM
////   at the deadline and SIGKILL if it is still there one end wait (2 s) later;
////   the call returns at the latest one more end wait after that (4 s after the
////   deadline), whatever the script printed or ignored. A program the script
////   started is the script's to end: it may still hold the output open when the
////   call returns.
//// - `run_to_end` has no deadline and sends no signal: the runner of
////   `control.sh`, whose lock a signal would free while its call goes on.

import gleam/int

/// What a script printed and the status it ended with.
pub type Finished {
  Finished(output: BitArray, status: Int)
}

/// Why a script gave no output and status.
pub type Failure {
  NotFound(path: String)
  NotExecutable(path: String)
  NotStarted(path: String, reason: String)
  DeadlineReached(deadline_ms: Int)
}

/// Runs the script at `path` with `environment` added to this program's, and
/// waits for it to end or for `deadline_ms` milliseconds to pass. A script
/// still running at the deadline is ended and gone when this returns, and what
/// it printed is discarded: the result has no output and no status.
pub fn run(
  path path: String,
  environment environment: List(#(String, String)),
  deadline_ms deadline_ms: Int,
) -> Result(Finished, Failure) {
  run_with(path:, arguments: [], environment:, deadline_ms:)
}

/// Runs the program at `path` with these arguments, each one argument of the
/// program, under `run`'s rules for the environment, the deadline and the
/// output.
@external(erlang, "dashboard_script_ffi", "run")
pub fn run_with(
  path path: String,
  arguments arguments: List(String),
  environment environment: List(#(String, String)),
  deadline_ms deadline_ms: Int,
) -> Result(Finished, Failure)

/// Runs the program at `path` with these arguments to its end, with no
/// deadline, and never sends it a signal: the caller waits for as long as the
/// script runs. For a script that must not be cut short (`control.sh`: a signal
/// to it frees its lock while the call it runs goes on). The result is
/// `run_with`'s, and never `DeadlineReached`.
@external(erlang, "dashboard_script_ffi", "run_to_end")
pub fn run_to_end(
  path path: String,
  arguments arguments: List(String),
  environment environment: List(#(String, String)),
) -> Result(Finished, Failure)

/// Why a script gave no output and status, in a sentence; `script` names it as
/// the sentence says it (`the state script`).
pub fn describe_failure(
  failure failure: Failure,
  script script: String,
) -> String {
  case failure {
    DeadlineReached(deadline_ms:) ->
      script
      <> " did not finish in "
      <> int.to_string(deadline_ms / 1000)
      <> " s"
    NotFound(path:) -> script <> " is not found: " <> path
    NotExecutable(path:) -> script <> " is not executable: " <> path
    NotStarted(path:, reason:) ->
      script <> " did not start (" <> path <> "): " <> reason
  }
}

/// The path of the executable called `name` on this program's search path, as a
/// shell would find it; a program is run by its path, so a name is looked up
/// first.
@external(erlang, "dashboard_script_ffi", "find_on_path")
pub fn find_on_path(name name: String) -> Result(String, Nil)
