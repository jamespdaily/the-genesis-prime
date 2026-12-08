//// The friendship add gate: how long a connection that sends a backlog of ignore and rival adds
//// (0x03B4) takes to have each answered. This is the stub of the tool: its row reader holds the
//// types and does nothing yet.

import genesis_prime/data/message/disconnect_reason.{type DisconnectReason}
import gleam/option.{type Option, None}

/// How a connection ended before its burst was settled.
pub type Ending {
  /// The socket closed, or a read of it failed, with the reason the socket gave.
  Closed(why: String)
  /// The server wrote 0x036A, which tells the client it is being disconnected.
  Disconnected(reason: DisconnectReason)
}

/// One frame the server wrote, or the end of the connection, as the burst reads it.
pub type Read {
  /// 0x03B5, the answer of an add: read at this many milliseconds from the write.
  Added(at_ms: Int)
  /// 0x03CB, the answer of an add that changed the type of a held entry.
  Retyped(at_ms: Int)
  /// 0x03C4, the refusal of an add, with its result number.
  Refused(at_ms: Int, result: Int)
  /// The pong of the ping.
  Ponged(at_ms: Int)
  /// 0x01C2 or 0x01D3, the answer of the chat line.
  ChatAnswered(at_ms: Int)
  /// Any other frame.
  Other
  /// The connection ended.
  Ended(by: Ending)
}

/// What the client read of the server in one burst.
pub type Heard {
  Heard(
    answers: List(Int),
    retyped: Int,
    refused: List(Int),
    last_ms: Int,
    pong_ms: Option(Int),
    chat_ms: Option(Int),
    others: Int,
    ended: Option(Ending),
  )
}

/// A burst that has read nothing.
pub fn nothing_heard() -> Heard {
  Heard(
    answers: [],
    retyped: 0,
    refused: [],
    last_ms: 0,
    pong_ms: None,
    chat_ms: None,
    others: 0,
    ended: None,
  )
}

/// What the burst has read once it has read `read`.
pub fn take(heard heard: Heard, read _read: Read) -> Heard {
  heard
}

/// How many of the burst's asks the server answered, with an add, a retype or a refusal.
pub fn settled(heard _heard: Heard) -> Int {
  0
}

/// How many of `asked` asks no answer was read for.
pub fn lost(heard _heard: Heard, asked _asked: Int) -> Int {
  0
}

pub fn main() -> Nil {
  panic as "the tool is not built yet"
}
