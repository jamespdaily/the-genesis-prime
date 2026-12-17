//// The connection shell as the actor Ranch starts: how it starts, what it
//// keeps off its heap, what it logs and under whose name, and how it ends.
//// Expected values come from these places.
//// - The shell's contract in the doc comment of `genesis_prime/connection/
////   shell`, as approved on the connection actor card: the start returns
////   before Ranch hands the socket over (Ranch's connection supervisor sends
////   the handshake only after `start_link` returns, so a start that waited for
////   it would serve one connection at a time); a client that is gone before
////   the handshake, or a socket whose options cannot be set, ends the
////   connection normally; a parent that stops before the handshake ends it;
////   waiting messages are kept off the heap; every line the process logs and
////   its crash report carry the connection and the peer; an exit from a
////   process other than the parent is ignored; a normal stop ends the
////   recording with its closing line and a crash leaves it without one.
//// - OTP: `process_flag(message_queue_data, off_heap)` is read back by
////   `process_info(Pid, message_queue_data)`; an exit signal from a process
////   other than the parent reaches a process that traps exits as a message.
//// - Ranch 2.3: `ranch:handshake` exits `{shutdown, _}` when the transport's
////   handshake returns an error.
//// Every wait is for an event, with a deadline a passing test never reaches.

import genesis_prime/platform/recording/wire_recording.{Cut, Recording, Took}
import genesis_prime/platform/recording/writer.{type Records}
import genesis_prime/platform/socket/frame
import genesis_prime/platform/socket/shell
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  type ConnectionInput, type ConnectionRule, type ConnectionStep, Accepted,
  Effects, Log, LogLine, LogWarning, OwnEffect, OwnEvent, PeerClosed, Read,
  ReadFailed, Rule, Stop, Stopping, TimerFired, Woken, Write, WriteFailed,
}
import gleam/bit_array
import gleam/erlang/atom
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import mug
import root/ask_support
import simplifile
import support/already_there
import support/driven_time
import support/event_wait
import support/mailbox_support
import support/recording_support
import tools/log_capture
import tools/open_wait
import tools/owned_test
import unitest

/// What a close can look like to the server.
type HangUp {
  Plain
  Reset
}

/// Where a process keeps its waiting messages.
type QueueData {
  OffHeap
  OnHeap
}

/// A line the logger took: its level, its text and its metadata.
type Line =
  #(String, String, List(#(String, String)))

@external(erlang, "connection_actor_support_ffi", "exports")
fn exports(module: atom.Atom) -> List(#(String, Int))

@external(erlang, "connection_actor_support_ffi", "message_queue_data")
fn message_queue_data(pid: Pid) -> QueueData

@external(erlang, "connection_actor_support_ffi", "socket_buffer")
fn socket_buffer(pid: Pid) -> Int

@external(erlang, "connection_actor_support_ffi", "socket_armed")
fn socket_armed(pid: Pid) -> Bool

@external(erlang, "connection_actor_support_ffi", "hang_up")
fn hang_up(port: Int, kind: HangUp) -> Int

@external(erlang, "connection_actor_support_ffi", "hand_over_to_failing_transport")
fn hand_over_to_failing_transport(pid: Pid, ref: shell.RanchRef) -> Nil

@external(erlang, "connection_actor_support_ffi", "hand_over_closed_socket")
fn hand_over_closed_socket(pid: Pid, ref: shell.RanchRef) -> Nil

@external(erlang, "erlang", "atom_to_binary")
fn atom_text(name: Name(Nil)) -> String

@external(erlang, "erlang", "make_ref")
fn new_ranch_ref() -> shell.RanchRef

/// The rule of these tests: writes the byte 1 as its first reply, echoes what
/// it reads, stops when the client leaves or the server stops, writes a line
/// to the log on a read starting with 0xAA, and crashes on one starting with
/// 0xEE.
fn quiet_rule() -> ConnectionRule(Nil, Nil, Nil, Nil, Nil) {
  Rule(name: "quiet_rule", settings: Nil, new: fn(_settings) { Nil }, step:)
}

fn step(
  state: Nil,
  input: ConnectionInput(Nil, Nil),
) -> #(Nil, ConnectionStep(Nil)) {
  case input.event {
    OwnEvent(Accepted(..)) -> #(state, Effects([OwnEffect(Write(<<1>>))]))
    OwnEvent(Read(<<0xEE, _:bits>>)) -> panic as "the planted crash"
    OwnEvent(Read(<<0xAA, _:bits>>)) -> #(
      state,
      Effects([
        Log(LogLine(
          level: LogWarning,
          text: "the planted line",
          about: step.no_one,
        )),
        OwnEffect(Write(<<2>>)),
      ]),
    )
    OwnEvent(Read(bytes:)) -> #(state, Effects([OwnEffect(Write(bytes))]))
    OwnEvent(PeerClosed)
    | OwnEvent(ReadFailed(..))
    | OwnEvent(WriteFailed(..))
    | Stopping(..) -> #(state, Effects([Stop]))
    OwnEvent(Woken(..))
    | OwnEvent(TimerFired(..))
    | OwnEvent(step.Answered(..))
    | step.WatchEnded(..) -> #(state, Effects([]))
  }
}

fn settings(
  wire_recorder: Option(Records),
) -> shell.Settings(Nil, Nil, Nil, Nil, Nil) {
  ask_support.driven_settings(
    rule: quiet_rule(),
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    wire_recorder:,
    scripts: ask_support.driven_scripts(driven_time.new()),
    send_deadline_ms: ask_support.beyond_the_test_ms,
    registry: None,
    locate: fn(_address) { Error(Nil) },
    deliver: fn(_address, _request) { Error(Nil) },
  )
}

fn start(wire_recorder: Option(Records)) -> ask_support.Server {
  ask_support.start_driven(
    rule: quiet_rule(),
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    wire_recorder:,
    scripts: ask_support.driven_scripts(driven_time.new()),
    registry: None,
    locate: fn(_address) { Error(Nil) },
    with: fn(builder) { builder },
  )
}

/// A client that has connected and been greeted, and its connection's process.
fn greeted(server: ask_support.Server) -> #(mug.Socket, Pid) {
  let client = ask_support.connect(server)
  assert ask_support.read_bytes(client, 1) == <<1>> as "the rule's first reply"
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  #(client, connection)
}

fn is_warning_or_error(line: Line) -> Bool {
  line.0 == "warning" || line.0 == "error"
}

fn metadata_of(line: Line, key: String) -> Result(String, Nil) {
  list.key_find(line.2, key)
}

/// Whether a line carries the connection and the client's address.
fn names_connection_and_peer(line: Line) -> Bool {
  case metadata_of(line, "connection"), metadata_of(line, "peer") {
    Ok(connection), Ok(peer) ->
      string.starts_with(connection, "{connection_id,")
      && string.contains(peer, "127.0.0.1")
    Ok(_), Error(Nil) | Error(Nil), Ok(_) | Error(Nil), Error(Nil) -> False
  }
}

// ---- the Erlang file ----

pub fn the_connections_erlang_file_exports_only_ranch_and_socket_calls_test() -> Nil {
  use <- owned_test.run(5000)
  let exported =
    exports(atom.create("genesis_prime_connection_shell_ffi"))
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  assert exported
    == [
      #("close", 1),
      #("handshake", 3),
      #("listener_port", 1),
      #("peer", 1),
      #("read_once", 1),
      #("send", 2),
      #("socket_message", 1),
      #("start_link", 3),
      #("start_listener", 5),
      #("suspend_listener", 1),
    ]
    as "Ranch's start callback and listener calls, the socket's calls and the decoder of its messages: no mailbox helper, timer or ask wait"
}

// ---- starting ----

// Whole server: fifty real clients connect at once to one listener, so only a listener holds the accept of each
pub fn fifty_clients_that_connect_at_once_each_get_their_first_reply_test() -> Nil {
  use <- owned_test.run(60_000)
  let server = start(None)
  // All fifty are connected before any is read: Ranch's connection supervisor
  // starts the connections one at a time, so a start that waited for the
  // handshake would leave the others with no reply until it gave up.
  let clients =
    list.map(list.repeat(Nil, 50), fn(_) { ask_support.connect(server) })
  list.each(clients, fn(client) {
    assert ask_support.read_bytes(client, 1) == <<1>>
      as "the rule's first reply"
  })
  ask_support.stop(server)
}

// Whole server: plain and reset hang-ups arrive at a listener's connection process, which only a real socket produces
/// This test guards the quiet ending of a connection whose client closes or
/// resets before its first read, not the handshake's own assertion, which the
/// two hand-over tests catch. It reads the whole node's log and attributes a
/// line to its clients by the port they connected from, which another test's
/// connection could reuse, so it is `serial`: no other test logs while it runs.
pub fn a_burst_of_plain_and_reset_hang_ups_logs_no_warning_or_error_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let server = start(None)
  let ports =
    list.append(
      list.map(list.repeat(Nil, 100), fn(_) { hang_up(server.port, Plain) }),
      list.map(list.repeat(Nil, 100), fn(_) { hang_up(server.port, Reset) }),
    )
  event_wait.until("every connection ended", fn() {
    ask_support.connections(server) == []
  })
  ask_support.stop(server)
  log_capture.stop(capture)
  let listener = atom_text(server.name)
  let ours = fn(line: Line) {
    string.contains(line.1, listener)
    || case metadata_of(line, "peer") {
      Ok(peer) ->
        list.any(ports, fn(port) {
          string.ends_with(peer, "," <> int.to_string(port) <> "}")
        })
      Error(Nil) -> False
    }
  }
  assert list.filter(
      already_there.drained(
        lines,
        because: "no signal of the 200 connections orders this look: the registry's list is Ranch's and the stop is the supervisor's, so it can only pass for the absence of an error line",
      ),
      fn(line) { is_warning_or_error(line) && ours(line) },
    )
    == []
    as "a client that closes or resets before the first read is no error: no line of these connections or of their listener at warning or error"
}

pub fn a_client_gone_before_the_handshake_ends_the_connection_normally_with_no_recording_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let #(reason, lines, files) = hand_over(hand_over_to_failing_transport)
  assert reason == process.Normal as "a normal end"
  assert files == Ok([]) as "no recording was opened"
  assert list.filter(lines, is_warning_or_error) == []
    as "and nothing is logged as an error"
  assert list.any(lines, fn(line) {
    line.0 == "debug"
    && string.contains(line.1, "left before the handshake finished")
  })
    as "the debug line says the client left"
}

pub fn a_socket_whose_options_cannot_be_set_ends_the_connection_normally_with_no_recording_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let #(reason, lines, files) = hand_over(hand_over_closed_socket)
  assert reason == process.Normal as "a normal end"
  assert files == Ok([]) as "no recording was opened"
  assert list.filter(lines, is_warning_or_error) == []
    as "and nothing is logged as an error"
  assert list.any(lines, fn(line) {
    line.0 == "debug"
    && string.contains(line.1, "socket options could not be set")
  })
    as "the debug line says the options failed, in words other than a client that left"
}

/// Starts a connection's process as Ranch's connection supervisor does, hands
/// it the socket by `hand_over`, and says how it ended, what it logged at
/// debug level and above, and what the wire recorder's folder holds.
fn hand_over(
  hand_over: fn(Pid, shell.RanchRef) -> Nil,
) -> #(
  process.ExitReason,
  List(Line),
  Result(List(String), simplifile.FileError),
) {
  use folder <- recording_support.in_folder
  use <- log_capture.at_level(atom.create("debug"))
  let ref = new_ranch_ref()
  let assert Ok(connection) =
    shell.start(ref, settings(Some(recording_support.records(folder))))
    as "the connection started before any handover"
  process.unlink(connection)
  let watched = process.monitor(connection)
  let lines = process.new_subject()
  let capture = log_capture.start_with_metadata(from: connection, into: lines)
  hand_over(connection, ref)
  let reason =
    ask_support.ended(
      watched: watched,
      what: "the connection to end after its handover",
    )
  log_capture.stop(capture)
  #(
    reason,
    already_there.drained(
      lines,
      because: "the connection logged in its own process, and its own DOWN was taken",
    ),
    simplifile.read_directory(folder),
  )
}

pub fn a_parent_that_stops_before_the_handshake_ends_the_connection_with_no_recording_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let assert Ok(connection) =
    shell.start(
      new_ranch_ref(),
      settings(Some(recording_support.records(folder))),
    )
    as "the connection started"
  process.unlink(connection)
  let watched = process.monitor(connection)
  // The test process is the parent. The connection traps exits only once it
  // holds the socket, so before that the parent's stop ends it.
  process.send_abnormal_exit(connection, atom.create("shutdown"))
  assert ask_support.ended(
      watched: watched,
      what: "the connection to end at its parent's stop",
    )
    == ask_support.shutdown()
    as "the connection ended with the parent's reason"
  assert simplifile.read_directory(folder) == Ok([])
    as "no recording was opened"
}

// ---- memory ----

// Whole server: the shell's heap is that of a process Ranch started under a listener
pub fn a_connection_keeps_its_waiting_messages_off_its_heap_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = start(None)
  let #(_client, connection) = greeted(server)
  case message_queue_data(connection) {
    OffHeap -> Nil
    OnHeap -> panic as "the connection keeps its waiting messages on its heap"
  }
  ask_support.stop(server)
}

// Whole server: the size of a read comes from the socket a listener's connection holds
pub fn no_read_a_rule_takes_holds_more_than_16384_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let server = start(Some(recording_support.records(folder)))
  let #(client, connection) = greeted(server)
  let watched = process.monitor(connection)
  let sent = 200_000
  assert mug.send(client, <<0:size(sent * 8)>>) == Ok(Nil)
    as "far more than one read holds, sent at once"
  assert ask_support.read_bytes(client, sent) == <<0:size(sent * 8)>>
    as "every byte reached the rule, which echoes what it reads"
  assert mug.shutdown(client) == Ok(Nil) as "the client left"
  assert ask_support.ended(
      watched: watched,
      what: "the connection to end after the client left",
    )
    == process.Normal
    as "the rule stopped when the client left"
  let assert Ok(Recording(lines:, ..)) =
    wire_recording.read(recording_support.wire_text_in(folder))
    as "the recording is whole"
  let reads =
    list.filter_map(lines, fn(line) {
      case line {
        Took(input: wire_recording.Read(bytes:), ..) ->
          Ok(bit_array.byte_size(bytes))
        Took(..) | wire_recording.TookBy(..) | wire_recording.Wrote(..) ->
          Error(Nil)
      }
    })
  assert list.all(reads, fn(size) { size <= 16_384 })
    as "the hold limit counts a whole frame and one read of at most 16,384 bytes"
  assert int.sum(reads) == sent as "the reads hold every byte sent"
  ask_support.stop(server)
}

// Whole server: the socket's buffer is an option of a socket a listener accepted
pub fn a_connections_socket_buffer_is_16384_bytes_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = start(None)
  let #(_client, connection) = greeted(server)
  assert socket_buffer(connection) == frame.read_limit
    as "the socket's buffer bounds one read, so a rule holds at most a whole frame and one read of bytes it has not taken"
  assert frame.read_limit == 16_384
    as "the server's choice of read size, stated here beside the held limit it adds to"
  ask_support.stop(server)
}

// ---- other processes' exits ----

// Whole server: an exit signal reaches the connection process Ranch started under a listener
pub fn an_exit_from_a_process_that_is_not_the_parent_gives_no_input_and_no_warning_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = start(None)
  let #(client, connection) = greeted(server)
  let lines = process.new_subject()
  let capture = log_capture.start_with_metadata(from: connection, into: lines)
  process.send_abnormal_exit(connection, atom.create("planted_exit"))
  // A marker from the same sender, after the exit: Erlang orders signals per
  // sender, so the marker's own warning is the first line the connection
  // logs, if the exit gave it none.
  mailbox_support.send_raw(connection, #(
    atom.create("marker_after_exit"),
    atom.create("marker_after_exit"),
  ))
  let #(level, text, _) =
    open_wait.received(from: lines, what: "the log line of the marker")
  log_capture.stop(capture)
  assert level == "warning" && string.contains(text, "marker_after_exit")
    as "the first line is the marker's stray warning, so the exit logged nothing"
  assert mug.send(client, <<5>>) == Ok(Nil)
  assert ask_support.read_bytes(client, 1) == <<5>>
    as "the connection took the exit as no input and goes on"
  ask_support.stop(server)
}

// ---- the log ----

// Whole server: the log line names the connection and the peer address of an accepted socket
pub fn a_line_the_rule_logs_carries_the_connection_and_the_peer_address_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = start(None)
  let #(client, connection) = greeted(server)
  let lines = process.new_subject()
  let capture = log_capture.start_with_metadata(from: connection, into: lines)
  assert mug.send(client, <<0xAA>>) == Ok(Nil)
  let line = open_wait.received(from: lines, what: "the log line of the rule")
  log_capture.stop(capture)
  assert line.0 == "warning" && line.1 == "the planted line"
  assert names_connection_and_peer(line)
    as "the line names the connection and the client's address"
  ask_support.stop(server)
}

// Whole server: the crash report names the connection and the peer address of an accepted socket
pub fn a_crash_report_carries_the_connection_and_the_peer_address_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = start(None)
  let #(client, connection) = greeted(server)
  let lines = process.new_subject()
  let capture = log_capture.start_with_metadata(from: connection, into: lines)
  assert mug.send(client, <<0xEE>>) == Ok(Nil) as "the byte that crashes it"
  let report = first_error(lines)
  log_capture.stop(capture)
  assert names_connection_and_peer(report)
    as "the crash report names the connection and the client's address"
}

// Whole server: the crash report of a connection process under a listener leaves out its mailbox
pub fn a_crash_report_leaves_out_the_messages_waiting_in_the_mailbox_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("serial")
  // The primary filter is the node's, so this test is serial and puts back
  // what it found.
  runtime.keep_mailboxes_out_of_crash_reports()
  let server = start(None)
  let #(client, connection) = greeted(server)
  let lines = process.new_subject()
  let capture = log_capture.start_with_metadata(from: connection, into: lines)
  // The shell writes its reply before it arms the socket's next read, so the
  // client can hold the reply while the socket is still passive. The state is
  // read between steps, after the arm.
  assert socket_armed(connection)
    as "the socket is armed before the shell is suspended, so the byte reaches its mailbox"
  // The connection is suspended, so the byte that crashes the rule is taken
  // first and the message behind it, which holds a fake session key, is still
  // waiting when the process crashes.
  ask_support.while_suspended(connection, fn() {
    assert mug.send(client, <<0xEE>>) == Ok(Nil) as "the byte that crashes it"
    event_wait.until("the byte waits in the mailbox", fn() {
      mailbox_support.tagged(connection, atom.create("tcp")) == 1
    })
    mailbox_support.send_raw(
      connection,
      #(atom.create("stray_message"), <<
        "a-fake-session-key":utf8,
      >>),
    )
  })
  let report = first_error(lines)
  log_capture.stop(capture)
  log_capture.remove_crash_report_filter()
  assert !string.contains(report.1, "a-fake-session-key")
    as "the crash report printed the mailbox, with the secret in it"
  assert names_connection_and_peer(report)
    as "and it still names the connection and the client's address"
}

/// The first line at error level, or a failure when none comes in time.
fn first_error(lines: Subject(Line)) -> Line {
  let line = open_wait.received(from: lines, what: "a log line at error level")
  case line.0 {
    "error" -> line
    _ -> first_error(lines)
  }
}

// ---- stopping ----

// Whole server: the recording is written by the server's connection under a listener and cut at a crash
pub fn a_crash_leaves_the_recording_without_its_closing_line_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let server = start(Some(recording_support.records(folder)))
  let #(client, connection) = greeted(server)
  let watched = process.monitor(connection)
  assert mug.send(client, <<0xEE>>) == Ok(Nil) as "the byte that crashes it"
  let assert process.Abnormal(_) =
    ask_support.ended(
      watched: watched,
      what: "the connection to end at the byte that crashes it",
    )
    as "the connection crashed"
  let assert Error(Cut(..)) =
    wire_recording.read(recording_support.wire_text_in(folder))
    as "a crash leaves no closing line, so the recording is cut and never replays"
  ask_support.stop(server)
}
