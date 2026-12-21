//// Random bytes a client could send a game connection, and what a connection may do with
//// them. The rule's tests (`connection/bad_bytes_sweep_test`) feed them to the connection's
//// rule at the three stages that take frames, and the real-socket tests
//// (`root/game_wire_bad_bytes_test`) send the cases that need a socket. The stages that hold an
//// ask or a timer take no frame (the shell feeds none while one is out), so
//// `root/link_rule_test` holds their rows.
//// - What the client sends: a frame is a 32-bit length that counts the whole frame, a 16-bit id
////   and the body, all little-endian (WriteMessageFrame 0x1403355e0); a length under 6 or over
////   131,070 is refused (ParseWrappedMessage 0x140331620, MessageSizeLimit 0x140335ec0).
//// - What a connection may do: go on, ask, or end with one error line that says why
////   (CLAUDE.md: bytes the client's own reader would refuse end the connection).

import genesis_prime/connection/connection as game_connection
import genesis_prime/link/routing.{type Arrival}
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/unit/exchange.{type Request}
import gleam/erlang/process
import gleam/list
import mug
import qcheck.{type Generator}
import tools/log_capture

/// The cases each property runs: at least 1,000 each, which the hand-back states.
pub const cases = 2000

/// A stage of the game connection that takes a frame.
pub type Stage {
  /// The hello is sent and the reply 0x058F awaited, under the base cipher.
  Connected
  /// In character select, under the session key.
  Select
  /// The player is in the world, under the session key.
  World
}

/// A stage, the connection in it and the cipher the client's messages are under there.
pub type Placed {
  Placed(stage: Stage, state: game_connection.State, cipher: Cipher)
}

/// The three stages, each built once: a read gives a new state and leaves this one as it was.
pub fn placed() -> List(Placed) {
  panic as "stub: placed is built in the commits after the tests"
}

/// The stages after the hello.
pub fn after_the_hello() -> List(Placed) {
  panic as "stub: after_the_hello is built in the commits after the tests"
}

/// The stage's name, for a failure's text.
pub fn name(stage: Stage) -> String {
  case stage {
    Connected -> "before the hello reply"
    Select -> "in character select"
    World -> "in the world"
  }
}

/// The routing table's stage.
pub fn routing_stage(stage: Stage) -> routing.Stage {
  case stage {
    Connected -> routing.BeforeHelloReply
    Select -> routing.AtCharacterSelect
    World -> routing.AtWorld
  }
}

/// The connection's step on the bytes, and the state after it.
pub fn read(
  placed _placed: Placed,
  bytes _bytes: BitArray,
) -> #(game_connection.State, ConnectionStep(Request)) {
  panic as "stub: read is built in the commits after the tests"
}

/// What a connection did with bytes that it may not do.
pub type Problem {
  Problem(what: String)
}

/// Whether a step is one a connection may take on any bytes: nothing, or one error line that
/// ends the connection (a stop, or the ask the player's place is saved by before it stops) and
/// writes nothing to a client that is no client. `Error` says what it did instead.
pub fn problem(_step: ConnectionStep(Request)) -> Result(Nil, Problem) {
  panic as "stub: problem is built in the commits after the tests"
}

/// Whether a step ends the connection with its one error line and writes nothing.
pub fn ends_with_an_error(_step: ConnectionStep(Request)) -> Bool {
  panic as "stub: ends_with_an_error is built in the commits after the tests"
}

/// Whether a step ends the connection, or asks for what it ends by.
pub fn ended_or_asked(_step: ConnectionStep(Request)) -> Bool {
  panic as "stub: ended_or_asked is built in the commits after the tests"
}

/// The text of the step's first error line, for a failure's text.
pub fn error_text(_step: ConnectionStep(Request)) -> String {
  panic as "stub: error_text is built in the commits after the tests"
}

// ---- what the client sends ----

/// A body of any bytes: mostly short, some long, some all zero or all 0xFF, so a reader gets
/// past its first fields.
pub fn bodies() -> Generator(BitArray) {
  panic as "stub: bodies is built in the commits after the tests"
}

/// What a body is sent as: the client's wrapper under the stage's cipher, or inside the
/// carrier 0x038C.
pub fn arriving(
  arrival _arrival: Arrival,
  message_id _message_id: Int,
  body _body: BitArray,
  cipher _cipher: Cipher,
) -> BitArray {
  panic as "stub: arriving is built in the commits after the tests"
}

/// Every row of the routing table: how its message arrives and its id.
pub fn rows() -> List(#(Arrival, Int)) {
  panic as "stub: rows is built in the commits after the tests"
}

/// A row of the routing table, any of them.
pub fn a_row() -> Generator(#(Arrival, Int)) {
  panic as "stub: a_row is built in the commits after the tests"
}

/// An id of a message with no row in the table for how it arrives, and no network message
/// (opcode.0x0, 0x1 and 0x2, which are taken before the wrapper is opened).
pub fn an_unknown_id(arrival _arrival: Arrival) -> Generator(Int) {
  panic as "stub: an_unknown_id is built in the commits after the tests"
}

/// The shapes of bytes a client could send: bytes with no frame in them, a frame whose length
/// lies, a plain frame of any id, and the client's wrapper or 0x038C around a message of any id
/// or around bytes that are no frame.
pub type Shape {
  Raw(bytes: BitArray)
  Lying(length: Int, message_id: Int, body: BitArray)
  Plain(message_id: Int, body: BitArray)
  Wrapped(message_id: Int, body: BitArray)
  WrappedInside(message_id: Int, body: BitArray)
  WrapperOfBytes(body: BitArray)
}

/// The bytes of a shape at a stage whose cipher is `cipher`.
pub fn bytes_of(shape _shape: Shape, cipher _cipher: Cipher) -> BitArray {
  panic as "stub: bytes_of is built in the commits after the tests"
}

/// An id of a message: half the time one the table routes, half the time any.
pub fn ids() -> Generator(Int) {
  panic as "stub: ids is built in the commits after the tests"
}

/// Any shape of bytes.
pub fn shapes() -> Generator(Shape) {
  panic as "stub: shapes is built in the commits after the tests"
}

/// The steps a connection takes on `bytes` read at once, and then in two reads cut at `cut`
/// (taken within the bytes): the first up to the cut and the second the rest, which only a
/// connection that has neither stopped nor asked takes.
pub fn read_in_two(
  placed _placed: Placed,
  bytes _bytes: BitArray,
  cut _cut: Int,
) -> List(ConnectionStep(Request)) {
  panic as "stub: read_in_two is built in the commits after the tests"
}

// ---- a real socket ----

/// A connection process of the listener, watched, with its log lines captured from then on.
pub type Watched {
  Watched(
    ended: process.Monitor,
    lines: process.Subject(#(String, String)),
    capture: log_capture.Capture,
  )
}

/// A raw client of the game listener, past the hello the server writes first.
pub fn connect(port _port: Int) -> mug.Socket {
  panic as "stub: connect is built in the commits after the tests"
}

/// The one connection of the listener, watched.
pub fn watch(listener _listener: process.Name(Nil)) -> Watched {
  panic as "stub: watch is built in the commits after the tests"
}

/// Waits for the watched connection to end, and gives the lines it logged as level and text.
pub fn lines_of_the_end(watched _watched: Watched) -> List(#(String, String)) {
  panic as "stub: lines_of_the_end is built in the commits after the tests"
}

/// The lines of one level.
pub fn of_level(
  lines lines: List(#(String, String)),
  level level: String,
) -> List(#(String, String)) {
  list.filter(lines, fn(line) { line.0 == level })
}

/// A new client of the listener sends a ping and gets its pong: the listener serves on.
pub fn serves_on(port _port: Int, number _number: Int) -> Bool {
  panic as "stub: serves_on is built in the commits after the tests"
}
