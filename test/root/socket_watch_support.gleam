//// A raw client of a started listener and the one connection process it was given, watched: what
//// the real-socket tests share to read that connection's log lines once it has ended.

import bots/login_client
import bots/socket_read
import gleam/erlang/process
import mug
import root/ask_support
import support/already_there
import tools/log_capture

/// A connection process of a listener, watched, with its log lines captured from then on.
pub type Watched {
  Watched(
    ended: process.Monitor,
    lines: process.Subject(#(String, String)),
    capture: log_capture.Capture,
  )
}

/// A raw client of the listener, past the hello the server writes first.
pub fn connect(port port: Int) -> mug.Socket {
  let client = login_client.connect(port)
  let assert [_hello] =
    login_client.read_frames(
      client:,
      have: <<>>,
      count: 1,
      limit: socket_read.Open,
    )
    as "the server greets the client first"
  client
}

/// The one connection of the listener, watched.
pub fn watch(listener listener: process.Name(Nil)) -> Watched {
  let assert [connection] = ask_support.connections_of(listener)
    as "one connection process"
  let lines = process.new_subject()
  Watched(
    ended: process.monitor(connection),
    lines:,
    capture: log_capture.start(from: connection, into: lines),
  )
}

/// Waits for the watched connection to end, and gives the lines it logged as level and text.
pub fn lines_of_the_end(watched watched: Watched) -> List(#(String, String)) {
  let _reason =
    ask_support.ended(watched: watched.ended, what: "the connection to end")
  log_capture.stop(watched.capture)
  already_there.drained(
    watched.lines,
    because: "the connection's own DOWN, taken above, follows every log line it wrote",
  )
}
