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

import bots/game_client
import bots/login_client
import bots/socket_read
import genesis_prime/connection/connection as game_connection
import genesis_prime/link/routing.{type Arrival, InsideWorldMessage, OnItsOwn}
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/encrypted_frame.{ClientWrapper}
import genesis_prime/platform/socket/frame
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/unit/exchange.{type Request}
import gleam/bit_array
import gleam/bool
import gleam/int
import gleam/list
import gleam/option
import gleam/pair
import gleam/result
import gleam/set
import mug
import platform/socket/body_generator
import qcheck.{type Generator}
import root/socket_watch_support as watch
import support/connection_rule_support as rule
import support/game_connection_support as connection_support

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
  [
    Placed(Connected, connection_support.connected(), connection_support.base()),
    Placed(Select, connection_support.in_select(), connection_support.keyed()),
    Placed(World, connection_support.in_world(), connection_support.keyed()),
  ]
}

/// The stages after the hello.
pub fn after_the_hello() -> List(Placed) {
  list.filter(placed(), fn(placed) { placed.stage != Connected })
}

/// The stage's name, for a failure's text.
pub fn name(stage: Stage) -> String {
  case stage {
    Connected -> "before the hello reply"
    Select -> "in character select"
    World -> "in the world"
  }
}

/// What a connection did with bytes that it may not do.
pub type Problem {
  Problem(what: String)
}

/// Whether a step is one a connection may take on any bytes: go on or ask with no error line, or
/// end the connection with one error line (a stop, or the ask the player's place is saved by
/// before it stops) and write nothing to a client that is no client. `Error` says what it did
/// instead.
pub fn problem(step: ConnectionStep(Request)) -> Result(Nil, Problem) {
  case rule.logs_of(step:, level: step.LogError) {
    [] ->
      case rule.stops(step) {
        True -> Error(Problem("the connection ends with no error line"))
        False -> Ok(Nil)
      }
    [line] ->
      case ended_or_asked(step) {
        False ->
          Error(Problem(
            "an error line and the connection goes on: " <> line.text,
          ))
        True ->
          case rule.writes(step) {
            [] -> Ok(Nil)
            _ -> Error(Problem("an error line and a write: " <> line.text))
          }
      }
    lines ->
      Error(Problem(
        "more than one error line: "
        <> int.to_string(list.length(lines))
        <> " of them",
      ))
  }
}

/// Whether a step ends the connection with its one error line and writes nothing.
pub fn ends_with_an_error(step: ConnectionStep(Request)) -> Bool {
  list.length(rule.logs_of(step:, level: step.LogError)) == 1
  && ended_or_asked(step)
  && rule.writes(step) == []
}

/// Whether a step ends the connection, or asks for what it ends by.
pub fn ended_or_asked(step: ConnectionStep(Request)) -> Bool {
  rule.stops(step) || option.is_some(rule.asked(step))
}

/// The text of the step's first error line, for a failure's text.
pub fn error_text(step: ConnectionStep(Request)) -> String {
  case rule.logs_of(step:, level: step.LogError) {
    [line, ..] -> line.text
    [] -> "no error line"
  }
}

// ---- what the client sends ----

/// A body of any bytes: mostly short, some long, some all zero or all 0xFF, so a reader gets
/// past its first fields.
pub fn bodies() -> Generator(BitArray) {
  qcheck.from_weighted_generators(#(6, body_generator.body(most: 300)), [
    #(1, filled(0)),
    #(1, filled(0xFF)),
  ])
}

fn filled(byte: Int) -> Generator(BitArray) {
  qcheck.bounded_int(from: 0, to: 96)
  |> qcheck.map(repeated(byte:, count: _))
}

/// `count` bytes of the same value.
pub fn repeated(byte byte: Int, count count: Int) -> BitArray {
  bit_array.concat(list.repeat(<<byte>>, count))
}

/// A frame's length and the id of the client's wrapper: the six bytes a reader takes first.
pub fn header(length length: Int) -> BitArray {
  <<
    length:size(32)-little,
    encrypted_frame.message_id(ClientWrapper):size(16)-little,
  >>
}

/// What a body is sent as: the client's wrapper under the stage's cipher, or inside the
/// carrier 0x038C.
pub fn arriving(
  arrival arrival: Arrival,
  message_id message_id: Int,
  body body: BitArray,
  cipher cipher: Cipher,
) -> BitArray {
  case arrival {
    OnItsOwn -> game_client.client_bytes(message_id:, body:, cipher:)
    InsideWorldMessage ->
      game_client.client_bytes(
        message_id: 0x038C,
        body: game_client.world_message_body(message_id:, body:),
        cipher:,
      )
  }
}

/// Every row of the routing table: how its message arrives and its id.
pub fn rows() -> List(#(Arrival, Int)) {
  list.append(
    list.map(routing.message_ids(arrival: OnItsOwn), fn(id) { #(OnItsOwn, id) }),
    list.map(routing.message_ids(arrival: InsideWorldMessage), fn(id) {
      #(InsideWorldMessage, id)
    }),
  )
}

/// A row of the routing table, any of them.
pub fn a_row() -> Generator(#(Arrival, Int)) {
  one_of(rows())
}

/// Any one of the items, which are not empty.
fn one_of(items: List(a)) -> Generator(a) {
  qcheck.bounded_int(from: 0, to: list.length(items) - 1)
  |> qcheck.map(fn(index) {
    let assert [item, ..] = list.drop(items, index)
      as "the index is within the items"
    item
  })
}

/// An id of a message with no row in the table for how it arrives. Every id is drawn, 0, 1 and
/// 2 too: every arrival is wrapped (in 0x0244, or inside 0x038C), and only an outer frame's id
/// is a network id (opcode.0x0, 0x1 and 0x2).
pub fn an_unknown_id(arrival arrival: Arrival) -> Generator(Int) {
  let taken = set.from_list(routing.message_ids(arrival:))
  // 0, 1 and 2 are drawn on their own now and then, so the run meets them.
  qcheck.from_weighted_generators(
    #(30, qcheck.bounded_int(from: 0, to: 0xFFFF)),
    [
      #(1, qcheck.constant(0)),
      #(1, qcheck.constant(1)),
      #(1, qcheck.constant(2)),
    ],
  )
  |> qcheck.map(fn(start) { next_unknown(taken:, id: start) })
}

fn next_unknown(taken taken: set.Set(Int), id id: Int) -> Int {
  use <- bool.guard(when: !set.contains(taken, id), return: id)
  next_unknown(taken:, id: { id + 1 } % 0x10000)
}

/// The shapes of bytes a client could send: bytes with no frame in them, a frame whose length
/// lies, a plain frame of any id, and the client's wrapper or 0x038C around a message of any id
/// or around bytes that are no frame.
pub type Shape {
  Raw(bytes: BitArray)
  Lying(length: Int, message_id: Int, body: BitArray)
  Plain(message_id: Int, body: BitArray)
  Wrapped(arrival: Arrival, message_id: Int, body: BitArray)
  WrapperOfBytes(body: BitArray)
}

/// What a shape is, for a failure's text.
pub fn describe(shape: Shape) -> String {
  case shape {
    Raw(bytes) -> "raw " <> int.to_string(bit_array.byte_size(bytes))
    Lying(length:, message_id:, ..) ->
      "a frame of "
      <> frame.message_text(message_id)
      <> " claiming "
      <> int.to_string(length)
    Plain(message_id:, ..) ->
      "a plain frame of " <> frame.message_text(message_id)
    Wrapped(arrival: OnItsOwn, message_id:, ..) ->
      frame.message_text(message_id)
    Wrapped(arrival: InsideWorldMessage, message_id:, ..) ->
      frame.message_text(message_id) <> " inside 0x038C"
    WrapperOfBytes(..) -> "a wrapper of bytes"
  }
}

/// The bytes of a shape at a stage whose cipher is `cipher`.
pub fn bytes_of(shape shape: Shape, cipher cipher: Cipher) -> BitArray {
  case shape {
    Raw(bytes:) -> bytes
    Lying(length:, message_id:, body:) -> <<
      length:size(32)-little,
      message_id:size(16)-little,
      body:bits,
    >>
    Plain(message_id:, body:) -> must_frame(message_id:, body:)
    Wrapped(arrival:, message_id:, body:) ->
      arriving(arrival:, message_id:, body:, cipher:)
    WrapperOfBytes(body:) ->
      must_frame(message_id: encrypted_frame.message_id(ClientWrapper), body:)
  }
}

fn must_frame(message_id message_id: Int, body body: BitArray) -> BitArray {
  let assert Ok(bytes) = frame.encode(message_id, body)
    as "the id fits 16 bits and the body is short"
  bytes
}

/// An id of a message: half the time one the table routes, half the time any.
pub fn ids() -> Generator(Int) {
  qcheck.from_generators(qcheck.bounded_int(from: 0, to: 0xFFFF), [
    one_of(list.map(rows(), pair.second)),
  ])
}

fn wrapped(arrival: Arrival) -> Generator(Shape) {
  qcheck.map2(ids(), bodies(), fn(message_id, body) {
    Wrapped(arrival:, message_id:, body:)
  })
}

/// Any shape of bytes.
pub fn shapes() -> Generator(Shape) {
  qcheck.from_weighted_generators(#(1, qcheck.map(bodies(), Raw)), [
    #(
      2,
      qcheck.map3(
        qcheck.from_generators(qcheck.bounded_int(from: 0, to: 20), [
          qcheck.bounded_int(from: 131_071, to: 0xFFFFFFFF),
          qcheck.bounded_int(from: 6, to: 400),
        ]),
        ids(),
        bodies(),
        Lying,
      ),
    ),
    #(1, qcheck.map2(ids(), bodies(), Plain)),
    #(4, wrapped(OnItsOwn)),
    #(4, wrapped(InsideWorldMessage)),
    #(1, qcheck.map(bodies(), WrapperOfBytes)),
  ])
}

/// The steps a connection takes on `bytes` read at once, and then in two reads cut at `cut`
/// (taken within the bytes): the first up to the cut and the second the rest, which only a
/// connection that has neither stopped nor asked takes.
pub fn read_in_two(
  placed placed: Placed,
  bytes bytes: BitArray,
  cut cut: Int,
) -> List(ConnectionStep(Request)) {
  let #(_, whole) = connection_support.read(state: placed.state, bytes:)
  let size = bit_array.byte_size(bytes)
  let at = cut % { size + 1 }
  let assert Ok(first) = bit_array.slice(bytes, 0, at)
    as "the cut is within the bytes"
  let assert Ok(rest) = bit_array.slice(bytes, at, size - at)
    as "the rest is within the bytes"
  let #(state, first_step) =
    connection_support.read(state: placed.state, bytes: first)
  case ended_or_asked(first_step) {
    True -> [whole, first_step]
    False -> {
      let #(_, second_step) = connection_support.read(state:, bytes: rest)
      [whole, first_step, second_step]
    }
  }
}

// ---- a real socket ----

/// A new client of the listener sends a ping and gets its pong: the listener serves on.
pub fn serves_on(port port: Int) -> Bool {
  let client = watch.connect(port:)
  login_client.send(client:, bytes: rule.ping(7))
  let heard =
    login_client.read_frames(
      client:,
      have: <<>>,
      count: 1,
      limit: socket_read.Open,
    )
  mug.shutdown(client) |> result.unwrap(Nil)
  heard == [frame.Frame(1, <<7>>)]
}
