//// The one failure a bot's socket raises: a connect to a closed port, a close, a failed
//// send or a wait that runs out. A tool that runs a bot reads it back by its shape
//// (`caught`), and a bug in the bot, which is a panic or a `let assert` that did not match,
//// is not one.

import exception.{type Exception}
import gleam/dynamic.{type Dynamic}

/// What the socket did, in the words a result file can write as the row's ending.
pub type Failure {
  /// The connect to `port` on this machine failed for `reason`.
  ConnectFailed(port: Int, reason: String)
  /// The connection ended while the client was `during` something.
  Closed(during: String)
  /// A send failed for `reason` while the client was `during` it.
  SendFailed(during: String, reason: String)
  /// The server wrote nothing within `wait_ms` while the client waited for `waiting_for`.
  Silent(waiting_for: String, wait_ms: Int)
  /// The server refused the client while it was `during` something, after `frames_seen`
  /// frames.
  Refused(during: String, frames_seen: Int)
}

/// Raises the failure.
pub fn fail(failure: Failure) -> a {
  let _ = failure
  panic as "socket_failure.fail is not built"
}

/// The failure a caught exception holds, or nothing when it is any other exception.
pub fn caught(exception: Exception) -> Result(Failure, Nil) {
  let _ = exception
  Error(Nil)
}

/// The failure an error term holds, as the exit of a process that crashed in `fail` gives it
/// first, or nothing when the term is any other error.
pub fn decode(raised: Dynamic) -> Result(Failure, Nil) {
  let _ = raised
  Error(Nil)
}
