//// What a bot's socket raises when it fails: one `socket_failure.Failure`, which a tool reads
//// back by its shape, and which a bug in the bot never is. Each test makes the failure on a
//// real loopback socket: a port nothing listens on, a peer that closes or resets, a socket the
//// client shut itself. A wait that runs out is in `tutorial_bot_wait_test`, which holds the
//// bound's real time.

import bots/game_client.{type Game}
import bots/login_client
import bots/socket_failure.{
  type Failure, Closed, ConnectFailed, Refused, SendFailed, Silent,
}
import bots/socket_read
import exception.{type Exception}
import gleam/erlang/process
import gleam/list
import mug
import support/frame_peer
import tools/dashboard_support
import tools/owned_test

/// How a piece of work ended.
type Ended {
  Returned
  Raised(Failure)
  Crashed(Exception)
}

fn ended(work: fn() -> a) -> Ended {
  case exception.rescue(work) {
    Ok(_) -> Returned
    Error(caught) ->
      case socket_failure.caught(caught) {
        Ok(failure) -> Raised(failure)
        Error(Nil) -> Crashed(caught)
      }
  }
}

fn game_on(socket: mug.Socket) -> Game {
  game_client.new(
    socket:,
    cipher: game_client.session_cipher(session_key: <<1:128>>),
    limit: socket_read.Open,
  )
}

/// A client connected to a listener of the test, and the listener.
fn connected() -> #(mug.Socket, frame_peer.Listener) {
  let #(listener, port) = frame_peer.listen()
  #(login_client.connect(port), listener)
}

/// A client socket that has shut itself, so a send on it fails. Only the first send on it gives
/// a closed socket (the next gives a socket not connected), so each send is made on its own.
fn shut() -> mug.Socket {
  let #(socket, _listener) = connected()
  let assert Ok(Nil) = mug.shutdown(socket) as "a socket shuts"
  socket
}

/// A game on a connection the peer has ended by `end`: closed or reset.
fn game_the_peer_ended(end: fn(frame_peer.Connection) -> Nil) -> Game {
  let #(socket, listener) = connected()
  end(frame_peer.accept(listener))
  game_on(socket)
}

pub fn a_raised_failure_decodes_back_to_the_same_value_and_a_bug_panic_does_not_decode_test() -> Nil {
  use <- owned_test.run(10_000)
  let failures = [
    ConnectFailed(port: 6600, reason: "the connection was refused"),
    Closed(
      during: "the game server's hello",
      reason: "the connection was closed",
    ),
    SendFailed(during: "a ping", reason: "the socket is closed"),
    Silent(waiting_for: "a pong", wait_ms: 20),
    Refused(during: "the login request", frames_seen: 3),
  ]
  list.each(failures, fn(failure) {
    assert ended(fn() { socket_failure.fail(failure) }) == Raised(failure)
      as "a failure raised is the failure caught"
  })
  let assert Crashed(_) = ended(fn() { panic as "a bug in the bot" })
    as "a panic is no failure"
  let assert Crashed(_) =
    ended(fn() {
      let assert Ok(first) = list.first([])
      first
    })
    as "a let assert that did not match is no failure"
  Nil
}

pub fn a_connect_to_a_closed_port_raises_connect_failed_with_the_port_test() -> Nil {
  use <- owned_test.run(20_000)
  let port = dashboard_support.free_port()
  let refused =
    ConnectFailed(port:, reason: mug.describe_error(mug.Econnrefused))
  assert ended(fn() { login_client.connect(port) }) == Raised(refused)
    as "login_client.connect"
  assert ended(fn() {
      game_client.connect(
        port:,
        account_id: 1,
        session_key: <<1:128>>,
        account_name: "a",
        limit: socket_read.Open,
      )
    })
    == Raised(refused)
    as "game_client.connect"
}

pub fn a_server_that_closes_before_its_hello_raises_closed_during_the_hello_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(listener, port) = frame_peer.listen()
  let _closer =
    process.spawn_unlinked(fn() {
      frame_peer.close(frame_peer.accept(listener))
    })
  assert ended(fn() {
      game_client.connect(
        port:,
        account_id: 1,
        session_key: <<1:128>>,
        account_name: "a",
        limit: socket_read.Open,
      )
    })
    == Raised(Closed(
      during: "the game server's hello",
      reason: mug.describe_error(mug.Closed),
    ))
    as "the game hello"
  let #(listener, port) = frame_peer.listen()
  let _closer =
    process.spawn_unlinked(fn() {
      frame_peer.close(frame_peer.accept(listener))
    })
  let auth = login_client.connect(port)
  assert ended(fn() {
      login_client.read_frames(
        client: auth,
        have: <<>>,
        count: 1,
        limit: socket_read.Open,
      )
    })
    == Raised(Closed(
      during: "the auth server to write 1 frame(s)",
      reason: mug.describe_error(mug.Closed),
    ))
    as "the auth read"
}

pub fn a_send_on_a_closed_socket_raises_send_failed_at_each_send_site_test() -> Nil {
  use <- owned_test.run(20_000)
  let reason = mug.describe_error(mug.Closed)
  assert ended(fn() { login_client.send(client: shut(), bytes: <<1>>) })
    == Raised(SendFailed(during: "a send to the login server", reason:))
    as "login_client.send"
  assert ended(fn() {
      game_client.answer_hello(
        socket: shut(),
        account_id: 1,
        session_key: <<1:128>>,
        account_name: "a",
        limit: socket_read.Open,
      )
    })
    == Raised(SendFailed(
      during: "the reply to the game server's hello",
      reason:,
    ))
    as "answering the hello"
  assert ended(fn() {
      game_client.send(game: game_on(shut()), message_id: 0x0001, body: <<>>)
    })
    == Raised(SendFailed(during: "a message to the game server", reason:))
    as "game_client.send"
  assert ended(fn() {
      game_client.send_world_then_ping(
        game: game_on(shut()),
        message_id: 0x0001,
        body: <<>>,
        number: 1,
      )
    })
    == Raised(SendFailed(
      during: "a world message and a ping to the game server",
      reason:,
    ))
    as "game_client.send_world_then_ping"
  assert ended(fn() { game_client.send_ping(game: game_on(shut()), number: 1) })
    == Raised(SendFailed(during: "a ping to the game server", reason:))
    as "game_client.send_ping"
}

pub fn a_read_that_meets_a_close_raises_closed_but_a_wait_for_the_close_ends_normally_test() -> Nil {
  use <- owned_test.run(30_000)
  let game = game_the_peer_ended(frame_peer.close)
  assert ended(fn() {
      game_client.read_until(game:, have: <<>>, found: fn(_) { False })
    })
    == Raised(Closed(
      during: "frames from the game server that satisfy the test's condition",
      reason: mug.describe_error(mug.Closed),
    ))
    as "read_until"
  let game = game_the_peer_ended(frame_peer.close)
  // A drain does not wait, so the test first waits until the client's socket has seen the close.
  // The look takes the close, so the drain's own read meets a socket that is not connected.
  let assert Error(mug.Closed) = socket_read.looking(game.socket)
    as "the peer's close reaches the client's socket"
  assert ended(fn() { game_client.drain(game:, have: <<>>) })
    == Raised(Closed(
      during: "the game server's messages, drained",
      reason: mug.describe_error(mug.Enotconn),
    ))
    as "drain"
  let #(socket, listener) = connected()
  frame_peer.close(frame_peer.accept(listener))
  assert ended(fn() {
      login_client.read_frames(
        client: socket,
        have: <<>>,
        count: 1,
        limit: socket_read.Open,
      )
    })
    == Raised(Closed(
      during: "the auth server to write 1 frame(s)",
      reason: mug.describe_error(mug.Closed),
    ))
    as "login_client.read_frames"
  let game = game_the_peer_ended(frame_peer.close)
  assert ended(fn() { game_client.await_closed(game:) }) == Returned
    as "a wait for the close, and the server closes"
  // The client's socket does not ask for a reset to be told as one, so it reads a reset as a close.
  let game = game_the_peer_ended(frame_peer.reset)
  assert ended(fn() { game_client.await_closed(game:) }) == Returned
    as "a wait for the close, and the server resets, which the client reads as a close"
  let #(socket, listener) = connected()
  frame_peer.close(frame_peer.accept(listener))
  assert ended(fn() { login_client.read_until_closed(client: socket) })
    == Returned
    as "login_client.read_until_closed, and the server closes"
}
