//// Bytes no client's own reader would write, sent to the real game listener over a socket: the
//// connection ends and the listener serves on. Expected values come from these places.
//// - The frame's length: under 6 or over 131,070 is refused as soon as its 4 bytes arrive
////   (ParseWrappedMessage 0x140331620, MessageSizeLimit 0x140335ec0), and the connection ends
////   with one error line and nothing written (CLAUDE.md).
//// - The second hello: 0x058F is the first message only (opcode.0x58f), so a second one in
////   character select is a protocol break (`genesis_prime/link/link`).
//// - A close in the middle of a frame: the client's own reader holds the bytes it has and waits
////   (`client_connection.hear`); a socket that closes is the client leaving, and the server's
////   choice, a guess, is to end the connection with no error line, as for a close between frames.
//// - The listener serves on: a new client's ping is answered with its pong (opcode.0x0, 0x1).

import bots/game_client
import bots/login_client
import genesis_prime/platform/login/guid
import genesis_prime/platform/store/store.{AccountId}
import gleam/bit_array
import gleam/erlang/process
import gleam/list
import gleam/result
import mug
import root/ask_support
import root/socket_watch_support as watch
import support/bad_bytes_support as bytes
import support/connection_rule_support as rule
import support/driven_time
import support/game_wire_support
import support/login_support
import tools/log_capture
import tools/owned_test

// Whole server: a length of 5 or of 131,071 sent to the game listener ends that connection with one error line and leaves the listener serving
pub fn a_length_under_the_header_or_over_the_limit_ends_the_game_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let started = login_support.start(time: driven_time.new())
  let port = login_support.ports(started).game_port
  list.each([5, 131_071], fn(length) {
    let besides = ask_support.connections_of(started.settings.game.listener)
    let #(client, watched) =
      watch.connected(port:, listener: started.settings.game.listener, besides:)
    login_client.send(client:, bytes: bytes.header(length:))
    let heard = login_client.read_until_closed(client:)
    let lines = watch.lines_of_the_end(watched:)
    assert heard == <<>>
      as "a client that is no client is written nothing before the close"
    assert list.length(log_capture.of_level(lines:, level: "error")) == 1
      as "one error line says why the connection ended"
    assert log_capture.of_level(lines:, level: "warning") == []
    assert bytes.serves_on(port:)
      as "a new client of the same listener is answered"
  })
  login_support.stop(started)
}

// Whole server: a second 0x058F from a client in character select ends that connection over the game listener's real socket
pub fn a_second_hello_ends_the_connection_over_a_real_socket_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(started, ports, account_id) =
    login_support.start_with_jim(time: driven_time.new())
  let game =
    game_wire_support.in_select(
      started:,
      port: ports.game_port,
      account: AccountId(account_id),
    )
  let watched =
    watch.watch(listener: started.settings.game.listener, besides: [])
  game_client.send(
    game:,
    message_id: 0x058F,
    body: game_client.hello_reply_body(
      account_id:,
      session_key: guid.to_wire(rule.guid_of(1)),
      account_name: "jim",
    ),
  )
  game_client.await_closed(game:)
  let lines = watch.lines_of_the_end(watched:)
  let assert [#(_, text)] = log_capture.of_level(lines:, level: "error")
    as "one error line says why the connection ended"
  assert text == "0x058F was sent a second time"
    as "the line names the second hello"
  assert bytes.serves_on(port: ports.game_port)
    as "a new client of the same listener is answered"
  login_support.stop(started)
}

// Whole server: a client that closes half way through a frame's header or body ends that connection with no error line and leaves the listener serving
pub fn a_close_in_the_middle_of_a_frame_ends_the_connection_quietly_test() -> Nil {
  use <- owned_test.run(60_000)
  let started = login_support.start(time: driven_time.new())
  let port = login_support.ports(started).game_port
  // A frame of 40 bytes of which 3 (inside the length), 6 (the whole header) and 20 have been sent.
  let whole = bit_array.append(bytes.header(length: 40), <<0:size(272)>>)
  list.each([3, 6, 20], fn(sent) {
    let besides = ask_support.connections_of(started.settings.game.listener)
    let #(client, watched) =
      watch.connected(port:, listener: started.settings.game.listener, besides:)
    let assert Ok(part) = bit_array.slice(whole, 0, sent)
      as "the part is within the frame"
    login_client.send(client:, bytes: part)
    mug.shutdown(client) |> result.unwrap(Nil)
    let #(reason, lines) = watch.the_end(watched:)
    assert reason == process.Normal
      as "a client that leaves ends its connection normally, not by a crash"
    assert log_capture.of_level(lines:, level: "error") == []
      && log_capture.of_level(lines:, level: "warning") == []
      as "a guess: the server ends the connection as it does for a close between frames, with no error or warning"
    assert bytes.serves_on(port:)
      as "a new client of the same listener is answered"
  })
  login_support.stop(started)
}
