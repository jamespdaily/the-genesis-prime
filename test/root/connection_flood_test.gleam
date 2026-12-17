//// A client that floods the auth listener of the server's real tree, over a
//// real socket, with the listener's wire recorder on: its connection is closed,
//// and the recording replays through the auth rule to the same stop. The auth
//// listener needs no game tables, so these run with no client. Expected values
//// come from these places.
//// - The rate: the auth bucket of the server's own settings
////   (`login_support.servers_auth_rate`), the burst a client may send at once.
//// - The ping and its pong, opcode.0x0 and opcode.0x1
////   (`connection_rule_support.pings`, `connection_rule_support.pong`).
//// - The bucket's refill: it counts the script's time (`genesis_prime/platform/socket/script`),
////   which these tests hold still, so a flood is charged at one instant.
//// - The size limit: no frame is over 131,070 bytes (MessageSizeLimit
////   0x140335ec0, `frame.size_limit`), so a length one over it is a frame the
////   client's own reader refuses.
//// - What the rules log: the rate's refusal is a warning and a protocol
////   break an error (`genesis_prime/platform/client_connection`), and both end the
////   connection with nothing written to the client.

import bots/login_client
import bots/socket_read
import genesis_prime/platform/client_connection
import genesis_prime/platform/login/auth_connection
import genesis_prime/platform/socket/frame
import gleam/bit_array
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/string
import root/ask_support
import support/already_there
import support/connection_rule_support as support
import support/driven_time
import support/login_settings_support
import support/login_support
import support/recording_support
import tools/log_capture
import tools/owned_test
import tools/wire_replay.{type Failure, type Logged}
import tools/wire_replay_support

/// What a flooded connection left behind: the bytes it wrote to the client
/// before it closed, the lines its process logged as level and text, and the
/// replay of its recording.
type Flooded {
  Flooded(
    heard: BitArray,
    lines: List(#(String, String)),
    replayed: #(Result(Nil, Failure), List(Logged)),
  )
}

// Whole server: a client past the rate on the auth listener gets pongs for at most its burst and is closed with one warning, over a real socket
pub fn a_client_past_the_rate_gets_pongs_for_at_most_its_burst_and_is_closed_with_one_warning_test() -> Nil {
  use <- owned_test.run(60_000)
  let burst = client_connection.burst(login_support.servers_auth_rate())
  let flooded = flood(sending: support.pings(count: burst + 1))
  let pongs = bit_array.byte_size(flooded.heard) / 7
  assert pongs == burst
    as "the bucket holds the burst, which is all answered, and one more is refused: the clock stands still, so no token is added however the pings arrive"
  assert flooded.heard == pongs_of(count: pongs)
    as "each pong answers its ping in order, and nothing else was written"
  let assert [#(_, text)] = of_level(flooded.lines, "warning")
    as "one warning line"
  assert string.contains(text, "faster")
    as "the line says the client sent faster than the rate allows"
  assert of_level(flooded.lines, "error") == []
}

// Whole server: the recording of the rate flood replays through a listener to the same pongs and the same stop
pub fn the_rate_floods_recording_replays_to_the_same_stop_test() -> Nil {
  use <- owned_test.run(60_000)
  let burst = client_connection.burst(login_support.servers_auth_rate())
  let flooded = flood(sending: support.pings(count: burst + 1))
  assert flooded.replayed.0 == Ok(Nil)
    as "the recording replays: the same pongs, then the server closes where it did"
  let assert [text] = replay_lines(flooded, "warning")
    as "the replay logs the rate's warning once, as the live connection did"
  assert string.contains(text, "faster")
  assert replay_lines(flooded, "error") == []
  Nil
}

// Whole server: a frame header over the size limit closes a real connection of the auth listener with one error and writes nothing to the client
pub fn a_frame_header_over_the_size_limit_is_closed_with_an_error_and_nothing_written_test() -> Nil {
  use <- owned_test.run(60_000)
  let flooded = flood(sending: header_over_the_limit())
  assert flooded.heard == <<>>
    as "nothing is written to a client that is no client"
  let assert [_] = of_level(flooded.lines, "error") as "one error line"
  assert of_level(flooded.lines, "warning") == []
}

// Whole server: the recording of the size-limit close replays through a listener to the same stop and the same error
pub fn the_size_floods_recording_replays_to_the_same_stop_test() -> Nil {
  use <- owned_test.run(60_000)
  let flooded = flood(sending: header_over_the_limit())
  assert flooded.replayed.0 == Ok(Nil)
    as "the recording replays: nothing is written, and the server closes where it did"
  assert list.length(replay_lines(flooded, "error")) == 1
    as "the replay logs the one error the live connection did"
  assert replay_lines(flooded, "warning") == []
  Nil
}

/// A frame header with a length one over the size limit, and message 0 as its
/// id: all the client's own reader needs to refuse it.
fn header_over_the_limit() -> BitArray {
  <<{ frame.size_limit + 1 }:size(32)-little, 0:size(16)-little>>
}

/// The pongs for `count` pings numbered from 0, as one run of bytes.
fn pongs_of(count count: Int) -> BitArray {
  int.range(from: 0, to: count, with: <<>>, run: fn(bytes, number) {
    <<bytes:bits, support.pong(number):bits>>
  })
}

/// Starts the tree with the auth listener on the server's own rate, its wire
/// recorder on and its clock held still (`driven_time`), so the bucket gains
/// no token whatever the speed of the machine, connects a client, reads its hello, sends it `sending` in
/// one write and reads until the server closes. It gives what the client heard,
/// what the connection's process logged and the replay of the connection's
/// recording through the auth rule on the same rate, made once the process has
/// ended.
fn flood(sending bytes: BitArray) -> Flooded {
  use folder <- recording_support.in_folder
  let started =
    login_support.start_recording_auth(
      rate: login_support.servers_auth_rate(),
      recorder: recording_support.wire_recorder(folder),
      time: driven_time.new(),
    )
  let client = login_client.connect(login_support.ports(started).auth_port)
  let assert [_hello] =
    login_client.read_frames(
      client:,
      have: <<>>,
      count: 1,
      limit: socket_read.Open,
    )
    as "the auth server greets the client first"
  let assert [connection] =
    ask_support.connections_of(started.settings.login.auth.listener)
    as "one connection process"
  let ended = process.monitor(connection)
  let lines = process.new_subject()
  let capture = log_capture.start(from: connection, into: lines)
  login_client.send(client:, bytes:)
  let heard = login_client.read_until_closed(client:)
  let _reason =
    ask_support.ended(watched: ended, what: "the flooded connection to end")
  log_capture.stop(capture)
  let lines =
    already_there.drained(
      lines,
      because: "the connection's own DOWN, taken above, follows every log line it wrote",
    )
  login_support.stop(started)
  wire_replay_support.empty_fixture(folder)
  let rate = login_support.servers_auth_rate()
  let rule =
    auth_connection.rule(
      auth_connection.Settings(..login_settings_support.auth_settings(), rate:),
    )
  Flooded(
    heard:,
    lines:,
    replayed: wire_replay_support.run_logged(folder:, rule:),
  )
}

/// The lines of one level, as `log_capture` names it.
fn of_level(
  lines: List(#(String, String)),
  level: String,
) -> List(#(String, String)) {
  list.filter(lines, fn(line) { line.0 == level })
}

/// The texts of the replay's lines of one level.
fn replay_lines(flooded: Flooded, level: String) -> List(String) {
  list.filter_map(flooded.replayed.1, fn(line) {
    case line.level == level {
      True -> Ok(line.text)
      False -> Error(Nil)
    }
  })
}
