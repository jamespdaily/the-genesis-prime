//// The error-level log lines the node writes while the sweep presses: a line or a process exit
//// in a press's window fails the part (`flag.Crashed`).

import gleam/erlang/process.{type Subject}
import gleam/list
import tools/log_capture.{type Capture}

/// A running watch of the node's log.
pub opaque type Watch {
  Watch(
    capture: Capture,
    lines: Subject(#(String, String, List(#(String, String)))),
  )
}

/// Starts to take the log lines of every process of the node, which is the only source that holds
/// the server's own processes (a capture of one process takes that process alone). Another test
/// running at the same time would write into it too: the part builds the tiered run in its
/// warm-up with no other test running, and the tests that plant an error are `serial`.
pub fn start() -> Watch {
  let lines = process.new_subject()
  Watch(capture: log_capture.start_all(into: lines), lines:)
}

/// The error-level lines written since the last call, oldest first: the logger's levels error,
/// critical, alert and emergency, each as its text. A process that exits abnormally writes
/// such a line (its crash report), so an exit is a line too.
pub fn lines(watch watch: Watch) -> List(String) {
  case process.receive(watch.lines, within: 0) {
    Ok(#(level, text, _metadata)) ->
      case list.contains(error_levels, level) {
        True -> [text, ..lines(watch:)]
        False -> lines(watch:)
      }
    Error(Nil) -> []
  }
}

const error_levels = ["error", "critical", "alert", "emergency"]

/// Stops the watch.
pub fn stop(watch watch: Watch) -> Nil {
  log_capture.stop(watch.capture)
}
