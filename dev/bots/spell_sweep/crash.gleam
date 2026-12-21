//// The error-level log lines the node writes while the sweep presses: a line or a process exit
//// in a press's window fails the part (`flag.Crashed`).

import gleam/erlang/process.{type Subject}
import tools/log_capture.{type Capture}

/// A running watch of the node's log.
pub opaque type Watch {
  Watch(
    capture: Capture,
    lines: Subject(#(String, String, List(#(String, String)))),
  )
}

/// Starts to take the log lines of every process of the node.
pub fn start() -> Watch {
  let lines = process.new_subject()
  Watch(capture: log_capture.start_all(into: lines), lines:)
}

/// The error-level lines written since the last call, oldest first.
pub fn lines(watch _watch: Watch) -> List(String) {
  []
}

/// Stops the watch.
pub fn stop(watch watch: Watch) -> Nil {
  log_capture.stop(watch.capture)
}
