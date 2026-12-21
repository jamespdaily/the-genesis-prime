//// A raw client of a started listener and the one connection process it was given, watched: what
//// the real-socket tests share to read that connection's log lines once it has ended.

import bots/login_client
import bots/socket_read
import gleam/erlang/process
import gleam/list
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

/// The one connection of the listener that is not among `besides`, watched. A caller takes
/// `besides` (`ask_support.connections_of`) before its client connects: a connection of an
/// earlier client, such as a probe that has closed and not yet been torn down, is among them
/// and is not mistaken for the one under test.
pub fn watch(
  listener listener: process.Name(Nil),
  besides besides: List(process.Pid),
) -> Watched {
  let assert [connection] =
    list.filter(ask_support.connections_of(listener), fn(pid) {
      !list.contains(besides, pid)
    })
    as "one connection process that is new since the client connected"
  let lines = process.new_subject()
  Watched(
    ended: process.monitor(connection),
    lines:,
    capture: log_capture.start(from: connection, into: lines),
  )
}

/// A raw client of the listener, connected past the hello, and the connection that is new since
/// `besides` was taken, watched. The order is the point: `besides` is taken first, then the
/// client connects, then the new connection is found.
pub fn connected(
  port port: Int,
  listener listener: process.Name(Nil),
  besides besides: List(process.Pid),
) -> #(mug.Socket, Watched) {
  let client = connect(port:)
  #(client, watch(listener:, besides:))
}

/// Waits for the watched connection to end, and gives how it ended and the lines it logged as
/// level and text.
pub fn the_end(
  watched watched: Watched,
) -> #(process.ExitReason, List(#(String, String))) {
  let reason =
    ask_support.ended(watched: watched.ended, what: "the connection to end")
  log_capture.stop(watched.capture)
  #(
    reason,
    already_there.drained(
      watched.lines,
      because: "the connection's own DOWN, taken above, follows every log line it wrote",
    ),
  )
}

/// Waits for the watched connection to end, and gives the lines it logged as level and text.
pub fn lines_of_the_end(watched watched: Watched) -> List(#(String, String)) {
  the_end(watched:).1
}
