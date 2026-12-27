//// The shell of a connection: the actor process that owns one client socket
//// and runs one `ConnectionRule` over it. It turns all that reaches the
//// process into the rule's inputs, carries out the rule's effects in order
//// and decides nothing, so what crosses the socket replays every decision
//// (genesis_prime/platform/recording/wire_recording).
////
//// ```
//// Ranch accept ─▶ genesis_prime_connection_shell_ffi:start_link ─▶ `start`
//// `Begin` ─▶ handshake, script, recording, registry join (genesis_prime/platform/socket/registry)
//// OwnEvent(Accepted(id, peer, seed, ordinal)) ─▶ step ─▶ effects, then the loop:
////   {tcp, bytes} ─▶ Read   {woken, message} ─▶ Woken   a timer ─▶ TimerFired
////   {tcp_closed} ─▶ PeerClosed   {tcp_error} ─▶ ReadFailed   a watch's DOWN ─▶ WatchEnded(id)
////   the parent's exit ─▶ Stopping(deadline)
//// ```
////
//// - A failed handshake ends the connection quietly: a debug line, nothing recorded (`begin`).
//// - Reads: buffered up to `frame.read_limit`, active once, re-armed after each step's effects, and
////   once at the start of each ask's wait (one arm out at a time): only an armed socket sees the
////   peer's close, and its port then closes itself (`exit_on_close`), so a connection that holds
////   many frames ends at the first write that fails as closed; the ask's wait does not select
////   the `tcp_closed` message, which waits in the mailbox. A replay's read is reassembled to its
////   recorded byte count, bound 5 s from the first part.
//// - A message no selector takes is dropped with a warning naming its kind, never its contents.
//// - Once the socket is held the parent's exit is `Stopping`; another process's is dropped.
//// - One `Now` per input, one call of the script's clock, none for a dropped message.
//// - After a close or a failed read the socket is read no more: a rule that has not stopped (it
////   waits for its unit's report to save the place) takes its mailbox, timers and watches.
//// - A failed write skips the step's later effects and becomes `WriteFailed`; past the send
////   deadline it fails as `SendTimedOut` and closes the socket.
//// - `Stop`: the remaining effects run, the socket closes and the closing line is recorded;
////   a rule ends the connection with `Stop` after `PeerClosed` or `ReadFailed`, and may take what
////   its mailbox and timers bring first.
//// - The server's stop is `Stopping` with a deadline of shutdown less the send deadline;
////   a rule not stopped in time is killed, its recording unclosed.
//// - A crash ends the actor with its reason; nothing restarts it and its recording never replays.
//// - A connection that records starts one writer (genesis_prime/platform/recording/writer) it owns,
////   writes its lines through it and puts it in the request that makes the player's unit
////   (`Settings.recorded`). A recording that cannot be written, or that a unit's shell found
////   failed (`RecordingFailed`), is logged and ends the process before that step's effects.
//// - An ask (`EffectsThenAsk`): the step's effects run first, then the `directory` is called and a
////   monitored wait runs until the ask's deadline; an unanswered ask is kept by tag.
//// - A tell: `Connection`, `Unit` or `ZoneChannel` through `deliver`, any other through its open
////   watch's `Tellable`, dropped with a warning when none; a `Creature` tell is a rule bug.
//// - **The player's other shell is counted** (genesis_prime/platform/socket/script): `finished` is
////   called when each step's effects are done, so a replay knows when the link has no step in
////   progress, and `dispatched` before a tell to a `Unit` the shell holds a watch on (its own
////   player's); a tell to another unit is a viewer's and not counted. A tell that finds no
////   process is balanced by the shell's own `finished`.
//// - `TellWatched` sends by the watch's own way, dropped silently when the watch found none.
//// - `JoinGroup`/`LeaveGroup` go through the registry in effect order.
//// - A delivered message is taken between steps as `OwnEvent(Woken)`; one during an ask waits.
//// - A watch: one `locate` call, the monitor kept under its id; a target no process holds becomes
////   `WatchEnded(id)` before the mailbox is read; an id already open ends the connection.
//// - A timer fires once by reference through the script's scheduler; a stale firing is dropped;
////   an id already running or negative (the shell's own) ends the connection.

import genesis_prime/data/gap
import genesis_prime/platform/recording/recorder.{type WriteError}
import genesis_prime/platform/recording/wire_recording.{type Side}
import genesis_prime/platform/recording/writer.{type Records, type Writer}
import genesis_prime/platform/seed
import genesis_prime/platform/service/service.{type Sent}
import genesis_prime/platform/socket/frame
import genesis_prime/platform/socket/registry.{type Registry}
import genesis_prime/platform/socket/script.{
  type Elapsed, type Issued, type Script, type Scripts,
}
import genesis_prime/platform/step/asking
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  type Ask, type ConnectionEffect, type ConnectionEvent, type ConnectionId,
  type ConnectionRule, type Effect, type Event, type Now, type SocketFailure,
  type TimerId, Accepted, Answered, CancelTimer, ConnectionId, Effects,
  EffectsThenAsk, Input, LogDebug, LogError, LogWarning, OwnEffect, OwnEvent,
  ReadFailed, StartTimer, StoppedWaiting, Stopping, Write, WriteFailed,
}
import genesis_prime/platform/step/timer as timer_book
import genesis_prime/platform/step/watch.{type Watches}
import gleam/bit_array
import gleam/dynamic.{type Dynamic}
import gleam/erlang/process.{type Pid, type Selector, type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/result

/// What every connection of one listener is started with.
pub type Settings(settings, state, message, answer, request) {
  Settings(
    rule: ConnectionRule(settings, state, request, message, answer),
    /// How long a write may wait for the socket before it fails as
    /// `SendTimedOut`.
    send_deadline_ms: Int,
    /// How long a connection has to stop once the server stops.
    shutdown_ms: Int,
    /// Where the bytes of each connection's socket reads and writes are
    /// recorded, a line for each input taken and each write given to the socket, which a
    /// failed send follows with a `write_failed` input line
    /// (genesis_prime/platform/recording/wire_recording), with the
    /// writer supervisor that starts the connection's writer; `None` unless GENESIS_RECORD_DIR
    /// turns recording on (genesis_prime/root/sitting).
    wire_recorder: Option(Records),
    /// Hands each connection, once the shell holds its socket, its own script:
    /// its seed, the clock that gives each input its `Now` and the scheduler
    /// its timers start through (genesis_prime/platform/socket/script). The server's
    /// is `script.operating_system`; a replay's gives each connection the
    /// script of its recording.
    scripts: Scripts,
    /// How the shell reaches the process a request names: it sends the
    /// request with `reply` and says where it went, or `Error(Nil)` when that
    /// process is not running. Made once at start from the services' names,
    /// with `service.call` and `platform/store/worker.ask`; a rule never sees it.
    directory: fn(request, Deadline, fn(answer) -> Nil) -> Result(Sent, Nil),
    /// Where each connection joins as it is accepted, so other processes
    /// find it by its id; `None` for a connection no process addresses (the
    /// login's).
    registry: Option(Registry(message)),
    /// How the shell finds the process a `Watch` names, with, for a process a
    /// rule tells, the way to tell it (`Tellable`: a function that sends it a
    /// request with no answer), from one lookup; `Error(Nil)` when it is not
    /// running or the lookup got no reply. Made once at start from the
    /// processes' names; a rule never sees it.
    locate: fn(step.Address) -> Result(watch.Found(fn(request) -> Nil), Nil),
    /// How the shell sends a request to the connection a `Connection` address
    /// names, which needs no watch: through the registry, as the services'
    /// sends are made; `Error(Nil)` when no connection is there, and the request
    /// is dropped. Made once at start; a rule never sees it.
    deliver: fn(step.Address, request) -> Result(Nil, Nil),
    /// The time a message carries when another shell of the connection's own player sent it
    /// (the unit's): the shell takes that input at the time the script's `caused` gives for it,
    /// and records no line for it, since the sender's input caused it. `None` for a message of
    /// any other process, which takes the clock's reading as any input does.
    stamped: fn(message) -> Option(Now),
    /// How a request that makes another shell of the player's life (the join that starts the
    /// unit) carries the connection's writer, so the unit's shell writes its inputs through it:
    /// the request with the writer put in, or the request as it is for any other. Made once at
    /// start by the root, so this shell knows no request type.
    recorded: fn(request, Writer) -> request,
  )
}

/// The listener's reference, which `ranch:handshake` takes the socket by.
pub type RanchRef

/// A client socket, owned by its connection's process.
type ClientSocket

/// Why the socket could not be taken from Ranch: the client was gone before the
/// handshake finished, or the socket's options could not be set.
type HandshakeFailure {
  ClientGone(failure: SocketFailure)
  SocketOptionsFailed(failure: SocketFailure)
}

/// What the socket sent the process, decoded from its Erlang message by
/// `genesis_prime_connection_shell_ffi:socket_message`.
type SocketMessage {
  Read(bytes: BitArray)
  ClosedByPeer
  FailedToRead(failure: SocketFailure)
}

/// Why asking the socket for its next read failed, decoded by
/// `genesis_prime_connection_shell_ffi:read_once`: the peer had closed the
/// socket while it was armed, and its close was waiting in the mailbox, or the
/// socket failed.
type ArmFailure {
  ClosedWhileArming
  FailedWhileArming(failure: SocketFailure)
}

/// Everything that reaches the actor, each as a typed value by its selector
/// (`selector`). A message no other selector takes is `Stray`.
type Mail(message, answer) {
  /// The first message: the actor sends it to itself as it starts, so the
  /// handshake runs after `start` has returned to Ranch.
  Begin
  FromSocket(message: SocketMessage)
  /// The exit of the parent, Ranch's connection supervisor: the server is
  /// stopping.
  ParentExited
  /// The exit of any other linked process, which the shell ignores.
  OtherExited
  /// Another process sent the connection a message (`registry.deliver`).
  Delivered(message: message)
  /// A timer fired: its message names the timer's id and the reference of the
  /// start it came from (`script.Elapsed`).
  TimerElapsed(timer: TimerId, reference: Reference)
  /// The bound of a held read fired, with the reference of the start it came
  /// from.
  HeldReadElapsed(reference: Reference)
  /// A monitored process ended: a watch's target or a kept ask's.
  Ended(down: process.Down)
  /// An ask's answer, tagged with the ask's reference, whether the shell
  /// still waits for it or not.
  AnswerArrived(tag: Reference, answer: answer)
  /// The recording's writer failed under a shell of the player other than this one (the
  /// unit's): the connection ends as for its own failed write.
  RecordingFailed(error: WriteError)
  /// A message no other selector takes.
  Stray(message: Dynamic)
}

/// A connection that has taken its socket: the socket, its script, the rule's
/// state, the recording files when there are any, the `Now` of the input whose
/// step is being carried out and the node's own monotonic time for it (the two
/// an ask's wait counts its deadline from), whether it is
/// taking what the socket delivers or putting one recorded read together, the
/// asks kept by their tags, the monitor of each watch the rule has open, each
/// timer it has running and the stop deadline of a stop that arrived during an
/// ask.
type Running(state, request) {
  Running(
    socket: ClientSocket,
    script: Script,
    state: state,
    wire: Option(Writer),
    at: step.Now,
    taken_ms: Int,
    reading: Reading,
    kept: asking.Kept,
    /// The watches the rule has open, which keep the way to tell each process
    /// a watch found until the watch ends or is dropped.
    watches: Watches(fn(request) -> Nil),
    timers: timer_book.Timers,
    stopping: Option(Int),
    /// The side the recording's closing line names: the client once the shell
    /// has taken the socket's close, the server until then. The rule may ask
    /// before it stops, so the step that stops is not always the one that took
    /// the close, and the side is kept from that input.
    closed_by: Side,
    /// Whether the socket has closed or failed: the shell reads it no more, and takes only the
    /// mailbox, the timers and the watches until the rule stops, so a rule that waits for the
    /// player's unit before it ends the connection (its save's report) is not given the same
    /// close again.
    socket_closed: Bool,
    /// Whether the socket is armed for its next message and the shell has not taken that
    /// message yet, so an ask that arms it during its wait (to see a close) and the next
    /// `wait_for_input` do not arm it twice and queue two messages.
    armed: Bool,
  )
}

/// How the connection takes what its socket delivers.
type Reading {
  /// The bytes that arrive are the next `Read` input. A server's connection is
  /// always here, since its script fixes no size for a read.
  TakeWhatArrives
  /// The script gave the byte count `wanted` of the next recorded read, which
  /// is more than has arrived: the connection holds `held` and takes no input
  /// until the rest has come, and then takes the one `Read`. `bound` is the
  /// time by which the rest must have come, started once at the first part, so
  /// parts that keep arriving do not put it off.
  Reassembling(held: BitArray, wanted: Int, bound: Bound)
}

/// The time a held read has to be completed, as the script's timer
/// (`script.held_read_timer`) counts it.
type Bound {
  /// The timer runs: its firing carries `reference`, and `cancel` ends it.
  BoundRunning(reference: Reference, cancel: timer_book.Cancel)
  /// The timer has fired: the shell no longer waits for the rest ahead of the
  /// mailbox, and holds what arrives.
  BoundPassed
}

/// Where the connection is: waiting to take its socket from Ranch, or open.
type Status(state, request) {
  /// Started by Ranch and holding its reference; `Begin` takes the socket.
  AwaitingHandshake(ranch_ref: RanchRef)
  Open(running: Running(state, request))
}

/// The actor's state: what it is started with and keeps for its life (the
/// settings, the parent, the subject its timers fire on, the subject its held
/// reads' bounds fire on, the subject its asks are answered on) and its status.
type Connection(settings, state, message, answer, request) {
  Connection(
    settings: Settings(settings, state, message, answer, request),
    parent: Pid,
    timers: Subject(Elapsed),
    held_reads: Subject(Elapsed),
    answers: Subject(#(Reference, answer)),
    recording_failures: Subject(WriteError),
    status: Status(state, request),
  )
}

/// How long `start` waits for the actor's initialiser, which returns at once.
const start_timeout_ms = 5000

/// Starts the connection's actor, linked to the calling process, which is
/// Ranch's connection supervisor and the shell's parent. Called only by
/// `genesis_prime_connection_shell_ffi:start_link`, and returns at once: the handshake runs
/// in the actor's first message, since Ranch sends it only after `start_link`
/// has returned.
pub fn start(
  ranch_ref ranch_ref: RanchRef,
  settings settings: Settings(settings, state, message, answer, request),
) -> Result(Pid, actor.StartError) {
  let parent = process.self()
  actor.new_with_initialiser(start_timeout_ms, fn(subject) {
    Ok(initialise(subject:, ranch_ref:, settings:, parent:))
  })
  |> actor.on_message(handle)
  |> actor.start
  |> result.map(fn(started) { started.pid })
}

/// Keeps the actor's waiting messages off its heap, queues `Begin` for itself
/// and returns, so Ranch's connection supervisor is never kept waiting. Exits
/// are not trapped yet: a parent that stops before the handshake ends the
/// actor, which holds no socket and no recording.
fn initialise(
  subject subject: Subject(Mail(message, answer)),
  ranch_ref ranch_ref: RanchRef,
  settings settings: Settings(settings, state, message, answer, request),
  parent parent: Pid,
) -> actor.Initialised(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
  Nil,
) {
  let _previous = process_flag(MessageQueueData, OffHeap)
  let answers = process.new_subject()
  let timers = process.new_subject()
  let held_reads = process.new_subject()
  let recording_failures = process.new_subject()
  process.send(subject, Begin)
  actor.initialised(Connection(
    settings:,
    parent:,
    timers:,
    held_reads:,
    answers:,
    recording_failures:,
    status: AwaitingHandshake(ranch_ref:),
  ))
  |> actor.selecting(selector(
    subject:,
    timers:,
    held_reads:,
    answers:,
    recording_failures:,
    parent:,
    registry: settings.registry,
  ))
  |> actor.returning(Nil)
}

/// Every message a connection takes, as `Mail`: its own subject (`Begin`), the
/// subject its timers fire on, the ask answers, what the socket sends, the exits of the
/// parent and of other processes, the messages other processes deliver, the
/// end of every monitored process and, last, any other message as `Stray`.
fn selector(
  subject subject: Subject(Mail(message, answer)),
  timers timers: Subject(Elapsed),
  held_reads held_reads: Subject(Elapsed),
  answers answers: Subject(#(Reference, answer)),
  recording_failures recording_failures: Subject(WriteError),
  parent parent: Pid,
  registry registry: Option(Registry(message)),
) -> Selector(Mail(message, answer)) {
  process.new_selector()
  |> process.select_other(Stray)
  |> process.select(subject)
  |> process.select_map(timers, fn(elapsed) {
    TimerElapsed(timer: elapsed.timer, reference: elapsed.reference)
  })
  |> process.select_map(held_reads, fn(elapsed) {
    HeldReadElapsed(reference: elapsed.reference)
  })
  |> process.select_map(answers, fn(reply) {
    AnswerArrived(tag: reply.0, answer: reply.1)
  })
  |> process.select_map(recording_failures, fn(error) {
    RecordingFailed(error:)
  })
  |> process.merge_selector(socket_and_exits(parent))
  |> select_delivered(registry)
  |> process.select_monitors(Ended)
}

/// The messages other processes deliver through the registry; a connection
/// with no registry is found by no process and takes none.
fn select_delivered(
  selector: Selector(Mail(message, answer)),
  registry: Option(Registry(message)),
) -> Selector(Mail(message, answer)) {
  case registry {
    Some(registry) -> registry.select_delivered(registry, selector, Delivered)
    None -> selector
  }
}

/// The first elements of the socket's messages, as the atoms `tcp`,
/// `tcp_closed` and `tcp_error`.
type SocketTag {
  Tcp
  TcpClosed
  TcpError
}

fn from_socket(sent: Dynamic) -> Mail(message, answer) {
  FromSocket(socket_message(sent))
}

/// Takes one message by the connection's status. `Begin` takes the socket
/// (`begin`); once open, a read, the peer's close, a read failure, the
/// parent's exit, a delivered message, a timer's firing or a watch's end is
/// the rule's next input (`take`), and the end or the answer of a kept ask,
/// a stale timer and another process's exit are dropped. A stray message is
/// dropped and logged by its kind.
fn handle(
  connection: Connection(settings, state, message, answer, request),
  mail: Mail(message, answer),
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  case connection.status {
    AwaitingHandshake(ranch_ref:) ->
      case mail {
        Begin -> begin(connection:, ranch_ref:)
        FromSocket(..)
        | ParentExited
        | OtherExited
        | Delivered(..)
        | TimerElapsed(..)
        | HeldReadElapsed(..)
        | Ended(..)
        | AnswerArrived(..)
        | RecordingFailed(..)
        | Stray(..) ->
          panic as "a connection takes Begin first: its initialiser queued it before Ranch could send anything"
      }
    Open(running:) ->
      case mail {
        Begin -> panic as "a connection takes Begin once"
        FromSocket(Read(bytes:)) ->
          read_arrived(
            connection:,
            running: Running(..running, armed: False),
            bytes:,
          )
        FromSocket(ClosedByPeer) ->
          take_next(
            connection:,
            running: Running(..running, armed: False),
            event: OwnEvent(step.PeerClosed),
          )
        FromSocket(FailedToRead(failure:)) ->
          take_next(
            connection:,
            running: Running(..running, armed: False),
            event: OwnEvent(step.ReadFailed(failure:)),
          )
        ParentExited -> {
          let now = running.script.clock(wire_recording.Stopping)
          take(
            connection:,
            running:,
            now:,
            event: Stopping(deadline_ms: stop_deadline(now, connection.settings)),
            recorded: True,
          )
        }
        OtherExited -> keep_open(connection:, running:)
        Delivered(message:) ->
          case connection.settings.stamped(message) {
            Some(stamp) ->
              take(
                connection:,
                running:,
                now: running.script.caused(stamp),
                event: OwnEvent(step.Woken(message:)),
                recorded: False,
              )
            None ->
              take_next(
                connection:,
                running:,
                event: OwnEvent(step.Woken(message:)),
              )
          }
        TimerElapsed(timer:, reference:) ->
          timer_elapsed(connection:, running:, timer:, reference:)
        HeldReadElapsed(reference:) ->
          held_read_elapsed(connection:, running:, reference:)
        Ended(down:) -> ended(connection:, running:, down:)
        AnswerArrived(tag:, ..) -> late_answer(connection:, running:, tag:)
        RecordingFailed(error:) -> wire_recording_failed(running.socket, error)
        Stray(message:) -> {
          runtime.log_stray(message:, shell: "connection shell")
          keep_open(connection:, running:)
        }
      }
  }
}

/// Takes the socket from Ranch, traps exits so the parent's stop arrives as a
/// message, sets the logger metadata of the process (connection and peer),
/// opens the recording, joins the registry and takes `Accepted` as the rule's
/// first input. A handshake that fails (a client gone, or a socket whose
/// options cannot be set) ends the connection quietly with `actor.stop`, with
/// a debug line, nothing to close and nothing recorded.
fn begin(
  connection connection: Connection(settings, state, message, answer, request),
  ranch_ref ranch_ref: RanchRef,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  let settings = connection.settings
  case handshake(ranch_ref, settings.send_deadline_ms, frame.read_limit) {
    Error(failure) -> {
      runtime.log(LogDebug, describe_handshake(failure), step.no_one)
      actor.stop()
    }
    Ok(socket) ->
      case settings.scripts() {
        Ok(issued) -> accepted(connection:, socket:, issued:)
        Error(Nil) -> {
          runtime.log(
            LogWarning,
            "no script for the connection, so it is closed",
            step.no_one,
          )
          close(socket)
          actor.stop()
        }
      }
  }
}

/// Takes `Accepted` as the rule's first input, with the seed of the script the
/// settings handed the connection and the `Now` its clock gives (the clock's
/// first call): traps exits so the parent's stop arrives as a message, sets the
/// logger metadata of the process (connection and peer), opens the recordings
/// and joins the registry.
fn accepted(
  connection connection: Connection(settings, state, message, answer, request),
  socket socket: ClientSocket,
  issued issued: Issued,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  let settings = connection.settings
  let script = issued.script
  process.trap_exits(True)
  let id = runtime.unique_id()
  let accepted = peer(socket)
  runtime.set_about(
    step.About(
      ..step.no_one,
      connection: Some(ConnectionId(id)),
      peer: Some(accepted),
    ),
  )
  let wire = open_recording(connection:, socket:, id:, issued:)
  join_registry(settings.registry, ConnectionId(id))
  let rule = settings.rule
  let now = script.clock(wire_recording.Accepted)
  take(
    connection:,
    running: Running(
      socket:,
      script:,
      state: rule.new(rule.settings),
      wire:,
      at: now,
      taken_ms: script.node_monotonic_ms(now),
      reading: TakeWhatArrives,
      kept: asking.no_kept(),
      watches: watch.new(),
      timers: timer_book.new(),
      stopping: None,
      closed_by: wire_recording.Server,
      socket_closed: False,
      armed: False,
    ),
    now:,
    event: OwnEvent(Accepted(
      connection: ConnectionId(id),
      peer: accepted,
      seed: seed.bytes(script.seed),
      ordinal: issued.ordinal,
    )),
    recorded: True,
  )
}

/// Opens the recording of the connection when its listener records, and starts the writer that
/// owns its file, owned by this process: a failed line a shell of the player other than this one
/// found is told to this connection (`RecordingFailed`). A recording that cannot be made or
/// started ends the connection.
fn open_recording(
  connection connection: Connection(settings, state, message, answer, request),
  socket socket: ClientSocket,
  id id: Int,
  issued issued: Issued,
) -> Option(Writer) {
  let settings = connection.settings
  case settings.wire_recorder {
    None -> None
    Some(records) -> {
      let opened =
        recorder.open_if(
          recorder: Some(records.recorder),
          rule_name: settings.rule.name,
          connection: id,
          accept_ordinal: issued.ordinal,
          seed: issued.script.seed,
        )
      case opened {
        Ok(Some(wire)) ->
          case
            writer.start(
              supervisor: records.writers,
              wire:,
              answer_ms: records.answer_ms,
              failed: fn(error) {
                process.send(connection.recording_failures, error)
              },
            )
          {
            Ok(started) -> Some(started)
            Error(error) -> wire_recording_failed(socket, error)
          }
        Ok(None) -> None
        Error(error) -> wire_recording_failed(socket, error)
      }
    }
  }
}

/// A sentence that says why the connection could not take its socket.
fn describe_handshake(failure: HandshakeFailure) -> String {
  case failure {
    ClientGone(failure:) ->
      "the client left before the handshake finished: "
      <> step.describe_socket_failure(failure)
    SocketOptionsFailed(failure:) ->
      "the socket options could not be set: "
      <> step.describe_socket_failure(failure)
  }
}

/// Joins the connection's group in the registry, when the settings hold one.
fn join_registry(
  registry: Option(Registry(message)),
  connection: ConnectionId,
) -> Nil {
  case registry {
    Some(registry) -> registry.join(registry:, connection:)
    None -> Nil
  }
}

/// Takes an input with the time the script's clock gives it, which is that
/// clock's one call for the input.
fn take_next(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  event event: Event(ConnectionEvent(message, answer)),
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  take(
    connection:,
    running:,
    now: running.script.clock(wire_input(event)),
    event:,
    recorded: True,
  )
}

/// The one way an input reaches the rule: the wire recorder writes its line,
/// the rule takes it, and the step's effects are carried out. `now` is
/// the one call of the script's clock that was made for this input (`take_next`
/// makes it; the three inputs whose `Now` an earlier decision needs make it
/// themselves), so the clock is called once for each input taken and for
/// nothing the shell drops.
fn take(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  now now: step.Now,
  event event: Event(ConnectionEvent(message, answer)),
  recorded recorded: Bool,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  case recorded {
    True ->
      case running.wire {
        None -> Nil
        Some(wire) ->
          case writer.taken(wire, at: now, input: wire_input(event)) {
            Ok(_sequence) -> Nil
            Error(unwritten) -> unwritten_ends(running.socket, unwritten)
          }
      }
    False -> Nil
  }
  let rule = connection.settings.rule
  let #(state, step) = rule.step(running.state, Input(now:, event:))
  let closing = case event {
    OwnEvent(step.PeerClosed) -> wire_recording.Client
    OwnEvent(Accepted(..))
    | OwnEvent(step.Read(..))
    | OwnEvent(Answered(..))
    | OwnEvent(step.TimerFired(..))
    | OwnEvent(ReadFailed(..))
    | OwnEvent(WriteFailed(..))
    | OwnEvent(step.Woken(..))
    | step.WatchEnded(..)
    | Stopping(..) -> running.closed_by
  }
  let running =
    Running(
      ..running,
      state:,
      at: now,
      taken_ms: running.script.node_monotonic_ms(now),
      closed_by: closing,
      socket_closed: running.socket_closed || closed_the_socket(event:),
    )
  case step {
    Effects(effects:) ->
      carry(connection:, running:, effects:, then: WaitForInput, closing:)
    EffectsThenAsk(effects:, ask:) ->
      carry(connection:, running:, effects:, then: MakeAsk(ask), closing:)
  }
}

/// Takes what the socket delivered as a `Read` input. The server's script fixes
/// no size (`script.NextRead`), so the bytes that arrived are the input. A
/// replay's script gives the byte count of the next recorded read; when fewer
/// bytes have arrived the connection is `Reassembling`: it holds them and arms
/// the socket again, taking no input, until it holds that many, so a read the
/// socket delivers in parts reaches the rule as the one recorded input, and no
/// other input (an answer, for one) is taken between the parts. Bytes held
/// beyond the count are part of the same input. A close or a failure of the
/// socket takes the held bytes with it.
fn read_arrived(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  bytes bytes: BitArray,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  let #(held, wanted, bound) = case running.reading {
    Reassembling(held: before, wanted:, bound:) -> #(
      <<before:bits, bytes:bits>>,
      Some(wanted),
      Some(bound),
    )
    TakeWhatArrives -> #(bytes, running.script.next_read(), None)
  }
  let held_count = bit_array.byte_size(held)
  case wanted {
    Some(wanted) if held_count < wanted ->
      case armed(running) {
        Ok(running) -> {
          let bound = case bound {
            Some(bound) -> bound
            None -> start_bound(connection:, running:)
          }
          let running =
            Running(..running, reading: Reassembling(held:, wanted:, bound:))
          case bound {
            BoundRunning(reference:, ..) ->
              wait_for_rest(connection:, running:, reference:)
            BoundPassed -> keep_open(connection:, running:)
          }
        }
        Error(failure) ->
          take_next(
            connection:,
            running: finish_reading(running),
            event: arm_failed(failure),
          )
      }
    Some(_) | None ->
      take_next(
        connection:,
        running: finish_reading(running),
        event: OwnEvent(step.Read(bytes: held)),
      )
  }
}

/// The running without a read in progress: its bound's timer, if one runs, is
/// cancelled, so a firing already sent is dropped when it arrives.
fn finish_reading(running: Running(state, request)) -> Running(state, request) {
  case running.reading {
    Reassembling(bound: BoundRunning(cancel:, ..), ..) -> cancel()
    Reassembling(bound: BoundPassed, ..) | TakeWhatArrives -> Nil
  }
  Running(..running, reading: TakeWhatArrives)
}

/// Starts the bound of a held read at its first part, through the script's
/// scheduler.
fn start_bound(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
) -> Bound {
  let reference = reference.new()
  let cancel =
    running.script.schedule(
      connection.held_reads,
      script.held_read_timer,
      reference,
      held_read_wait_ms,
    )
  BoundRunning(reference:, cancel:)
}

/// Marks the bound of the held read passed when `reference` is the running
/// bound's; any other firing is dropped.
fn held_read_elapsed(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  reference reference: Reference,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  case running.reading {
    Reassembling(held:, wanted:, bound: BoundRunning(reference: current, ..))
      if current == reference
    ->
      keep_open(
        connection:,
        running: Running(
          ..running,
          reading: Reassembling(held:, wanted:, bound: BoundPassed),
        ),
      )
    Reassembling(..) | TakeWhatArrives -> keep_open(connection:, running:)
  }
}

/// How long the shell waits for the rest of a read it holds part of, counted
/// from the first part on the script's scheduler: the bound that ends the wait
/// when the rest never comes.
const held_read_wait_ms = 5000

/// Waits for the rest of a read the shell holds part of, with a selective
/// receive that takes only the socket's messages, the exits (the parent's is
/// the server's stop, another process's is dropped) and the firing of the
/// bound with `reference`, which the first part started. Everything else, a
/// delivered message, a timer, a watch's end, a late answer, stays in the
/// mailbox, so the read is taken before any of it and the rule gets the inputs
/// in the order the recording holds. A message the wait takes is handled as the
/// actor would handle it. When the bound fires, the shell stops waiting and the
/// actor takes the next message of the mailbox, the bytes still held.
fn wait_for_rest(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  reference reference: Reference,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  let selector =
    socket_and_exits(connection.parent)
    |> process.select_map(connection.held_reads, fn(elapsed) {
      HeldReadElapsed(reference: elapsed.reference)
    })
  handle(
    Connection(..connection, status: Open(running:)),
    receive_for_rest(selector:, reference:),
  )
}

/// The next message of `selector` other than another process's exit and the
/// firing of a bound other than `reference`'s, which are dropped.
fn receive_for_rest(
  selector selector: Selector(Mail(message, answer)),
  reference reference: Reference,
) -> Mail(message, answer) {
  let mail = process.selector_receive_forever(selector)
  case mail {
    OtherExited -> receive_for_rest(selector:, reference:)
    HeldReadElapsed(reference: fired) if fired != reference ->
      receive_for_rest(selector:, reference:)
    Begin
    | FromSocket(..)
    | ParentExited
    | Delivered(..)
    | TimerElapsed(..)
    | HeldReadElapsed(..)
    | Ended(..)
    | AnswerArrived(..)
    | RecordingFailed(..)
    | Stray(..) -> mail
  }
}

/// The socket's messages and the exits, as `Mail`: what the shell takes while it
/// waits for the rest of a read.
fn socket_and_exits(parent: Pid) -> Selector(Mail(message, answer)) {
  process.new_selector()
  |> process.select_record(tag: Tcp, fields: 2, mapping: from_socket)
  |> process.select_record(tag: TcpClosed, fields: 1, mapping: from_socket)
  |> process.select_record(tag: TcpError, fields: 2, mapping: from_socket)
  |> process.select_trapped_exits(fn(exit) {
    case exit.pid == parent {
      True -> ParentExited
      False -> OtherExited
    }
  })
}

/// The kind of an input as the wire recording keeps it.
fn wire_input(
  event: Event(ConnectionEvent(message, answer)),
) -> wire_recording.Input {
  case event {
    OwnEvent(Accepted(..)) -> wire_recording.Accepted
    OwnEvent(step.Read(bytes:)) -> wire_recording.Read(bytes:)
    OwnEvent(Answered(outcome:, ..)) ->
      wire_recording.Answered(outcome: wire_recording.outcome_taken(outcome:))
    OwnEvent(step.TimerFired(timer: step.TimerId(number))) ->
      wire_recording.TimerFired(timer: number)
    OwnEvent(step.PeerClosed) -> wire_recording.PeerClosed
    OwnEvent(ReadFailed(..)) -> wire_recording.ReadFailed
    OwnEvent(WriteFailed(..)) -> wire_recording.WriteFailed
    OwnEvent(step.Woken(..)) -> wire_recording.Woken
    step.WatchEnded(..) -> wire_recording.WatchEnded
    Stopping(..) -> wire_recording.Stopping
  }
}

/// What the shell does once a step's effects are carried out.
type Then(request) {
  /// Take the next input.
  WaitForInput
  /// Make this ask and wait for its outcome.
  MakeAsk(ask: Ask(request))
  /// End the process, the connection ended by `by`: the step held a `Stop`,
  /// which drops its ask.
  EndProcess(by: Side)
}

/// Carries out the effects in order, then does what `then` says. A `Stop`
/// among the effects does not end the step: the effects after it are carried
/// out, then the process ends, and a failed write after it ends the process
/// with no `WriteFailed` input.
fn carry(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  effects effects: List(Effect(ConnectionEffect(request))),
  then then: Then(request),
  closing closing: Side,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  case effects {
    [] -> finish(connection:, running:, then:)
    [effect, ..later] ->
      carry_effect(connection:, running:, effect:, later:, then:, closing:)
  }
}

/// Carries out one effect, then the later ones with `carry`: a write (a
/// failed one is the next input, `WriteFailed`, or, after a `Stop`, ends the
/// connection with a warning), a log line, a `Stop`, a watch or unwatch, a
/// timer started through the script's scheduler on the connection's timer
/// subject, or cancelled.
fn carry_effect(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  effect effect: Effect(ConnectionEffect(request)),
  later later: List(Effect(ConnectionEffect(request))),
  then then: Then(request),
  closing closing: Side,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  case effect {
    OwnEffect(Write(bytes:)) -> {
      // The line takes its sequence before the socket is given the bytes, so a client's answer
      // on any connection is taken after it.
      case running.wire {
        None -> Nil
        Some(wire) ->
          case writer.sent(wire, bytes:) {
            Ok(_sequence) -> Nil
            Error(unwritten) -> unwritten_ends(running.socket, unwritten)
          }
      }
      case send(running.socket, bytes), then {
        Ok(Nil), _ ->
          carry(connection:, running:, effects: later, then:, closing:)
        Error(failure), EndProcess(..) -> {
          mark_failed_write(running:, failure:)
          runtime.log(
            LogWarning,
            "a write after the rule's Stop failed ("
              <> step.describe_socket_failure(failure)
              <> "), so the connection ends",
            step.no_one,
          )
          running.script.finished()
          stop(running:, by: wire_recording.Server)
        }
        Error(failure), MakeAsk(..) | Error(failure), WaitForInput -> {
          running.script.finished()
          take_next(
            connection:,
            running:,
            event: OwnEvent(WriteFailed(failure:)),
          )
        }
      }
    }
    step.Log(line:) -> {
      runtime.log(line.level, line.text, line.about)
      carry(connection:, running:, effects: later, then:, closing:)
    }
    step.Stop ->
      carry(
        connection:,
        running:,
        effects: later,
        then: EndProcess(by: closing),
        closing:,
      )
    step.Watch(watch:, target:) ->
      carry(
        connection:,
        running: open_watch(connection:, running:, watch:, target:),
        effects: later,
        then:,
        closing:,
      )
    step.Unwatch(watch:) ->
      carry(
        connection:,
        running: Running(
          ..running,
          watches: watch.close(watches: running.watches, watch:),
        ),
        effects: later,
        then:,
        closing:,
      )
    OwnEffect(StartTimer(timer:, after_ms:)) ->
      carry(
        connection:,
        running: start_timer(connection:, running:, timer:, after_ms:),
        effects: later,
        then:,
        closing:,
      )
    OwnEffect(step.Tell(to:, request:)) -> {
      tell(connection:, running:, to:, request:)
      carry(connection:, running:, effects: later, then:, closing:)
    }
    OwnEffect(CancelTimer(timer:)) ->
      carry(
        connection:,
        running: cancel_timer(running:, timer:),
        effects: later,
        then:,
        closing:,
      )
    OwnEffect(step.TellWatched(watch:, request:)) -> {
      case watch.sender_of(watches: running.watches, watch:) {
        Ok(sender) -> sender(request)
        Error(Nil) -> Nil
      }
      carry(connection:, running:, effects: later, then:, closing:)
    }
    OwnEffect(step.JoinGroup(address:)) -> {
      join_group(connection:, address:)
      carry(connection:, running:, effects: later, then:, closing:)
    }
    OwnEffect(step.LeaveGroup(address:)) -> {
      leave_group(connection:, address:)
      carry(connection:, running:, effects: later, then:, closing:)
    }
  }
}

/// Makes the connection's process a member of the registry's group at
/// `address` (`registry.join_group`); a connection with no registry in its
/// settings has no group to join, which is a bug of the rule that asked.
fn join_group(
  connection connection: Connection(settings, state, message, answer, request),
  address address: step.Address,
) -> Nil {
  case connection.settings.registry {
    Some(registry) -> registry.join_group(registry:, address:)
    None -> panic as "a rule joined a group on a connection with no registry"
  }
}

/// Removes the connection's process from the registry's group at `address`
/// (`registry.leave_group`).
fn leave_group(
  connection connection: Connection(settings, state, message, answer, request),
  address address: step.Address,
) -> Nil {
  case connection.settings.registry {
    Some(registry) -> registry.leave_group(registry:, address:)
    None -> panic as "a rule left a group on a connection with no registry"
  }
}

/// Monitors the process the address names under the watch's id, with the way
/// to tell it when the lookup found one.
fn open_watch(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  watch watch: step.WatchId,
  target target: step.Address,
) -> Running(state, request) {
  Running(
    ..running,
    watches: watch.open(
      watches: running.watches,
      watch:,
      address: target,
      target: connection.settings.locate(target),
      shell: "connection shell",
    ),
  )
}

/// Tells the process at the address the request. A connection is sent it
/// through the settings' `deliver`, which finds it in the registry; one that
/// has ended drops it, as a send to a gone process is dropped, with no line
/// since a player's viewers end all the time. The who list's index and table go
/// through `deliver` too, with no watch: a tell that finds neither is dropped. A creature
/// is told by its map alone: a rule that tells one has a bug, logged as an error, and
/// nothing is sent. Any other process is told through the way the open watch on that
/// address found, so a move costs no lookup, and a tell to an address no open watch found
/// a process for is dropped with a warning: the watch was dropped, the process ended, or it
/// was never running.
fn tell(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  to to: step.Address,
  request request: request,
) -> Nil {
  case to {
    step.Connection(..)
    | step.ZoneChannel(..)
    | step.RealmChannel(..)
    | step.GuildChannel(..)
    | step.HomeVisitors(..)
    | step.CustomChannel(..)
    | step.WhoIndex
    | step.WhoTable -> {
      let _delivered = connection.settings.deliver(to, request)
      Nil
    }
    // A tell to the unit this connection watches is a tell to a peer shell of its player, which
    // the script counts as work in flight until that unit finishes the step it takes it in; one
    // that finds no process is never taken, so the count is balanced here. A tell to any other
    // unit is a viewer's and counts for nothing.
    step.Unit(..) ->
      case watch.names(watches: running.watches, address: to) {
        True -> {
          running.script.dispatched()
          case connection.settings.deliver(to, request) {
            Ok(Nil) -> Nil
            Error(Nil) -> running.script.finished()
          }
        }
        False -> {
          let _delivered = connection.settings.deliver(to, request)
          Nil
        }
      }
    step.Creature(..) ->
      runtime.log(
        LogError,
        "a rule told a creature directly, which a connection does not: a creature is told through its map",
        step.no_one,
      )
    step.Sessions
    | step.HandOff
    | step.Store
    | step.Maps
    | step.Map(..)
    | step.CharacterNamed(..)
    | step.Groups
    | step.Guilds
    | step.Channels
    | step.Trades ->
      case watch.sender_at(watches: running.watches, address: to) {
        Ok(sender) -> sender(request)
        Error(Nil) ->
          runtime.log(
            LogWarning,
            "a tell was dropped: no open watch holds a process at its address",
            step.no_one,
          )
      }
  }
}

/// Starts the timer the rule named, with a reference of its own that its
/// timeout carries; an id already running, or a negative one, which the shell
/// keeps for its own timers (`script.held_read_timer`), ends the connection.
fn start_timer(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  timer timer: TimerId,
  after_ms after_ms: Int,
) -> Running(state, request) {
  let started = case timer {
    step.TimerId(id) if id < 0 -> Error(NegativeTimerId)
    step.TimerId(_) ->
      timer_book.start(timers: running.timers, timer:, schedule: fn(reference) {
        running.script.schedule(connection.timers, timer, reference, after_ms)
      })
      |> result.replace_error(TimerIdRunning)
  }
  case started {
    Ok(timers) -> Running(..running, timers:)
    Error(NegativeTimerId) -> {
      runtime.log(
        LogError,
        "a rule started a timer whose id is negative, which the connection shell does not carry out",
        step.no_one,
      )
      close(running.socket)
      panic as "a rule started a timer whose id is negative"
    }
    Error(TimerIdRunning) -> {
      runtime.log(
        LogError,
        "a rule started a timer whose id is already running, which the connection shell does not carry out",
        step.no_one,
      )
      close(running.socket)
      panic as "a rule started a timer whose id is already running"
    }
  }
}

/// Why the shell does not start a rule's timer.
type TimerRefused {
  NegativeTimerId
  TimerIdRunning
}

/// Cancels the timer the rule named and forgets it. A timeout already sent is
/// discarded when it arrives, since no timer holds its reference.
fn cancel_timer(
  running running: Running(state, request),
  timer timer: TimerId,
) -> Running(state, request) {
  Running(..running, timers: timer_book.cancel(timers: running.timers, timer:))
}

/// What the shell does after a step's effects. A step that ends in an ask
/// when a stop arrived during an earlier ask gets `Answered(_, StoppedWaiting)`
/// at once, with no call to the directory. That leaves undone each later ask of a chain
/// once the stop is noted, such as the map's leave after a camp's save: only the ask that
/// was out when the stop came is waited for (`gaps`).
fn finish(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  then then: Then(request),
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  running.script.finished()
  case then, running.stopping {
    EndProcess(by:), _ -> stop(running:, by:)
    MakeAsk(ask:), None -> make_ask(connection:, running:, ask:)
    MakeAsk(ask:), Some(_) ->
      take_next(
        connection:,
        running:,
        event: OwnEvent(Answered(ask: ask.ask, outcome: StoppedWaiting)),
      )
    WaitForInput, _ -> wait_for_input(connection:, running:)
  }
}

/// Before the next message is taken: the end of each watch of a target no
/// process holds, in the order opened, as `WatchEnded`; then a stop that
/// arrived during an ask, as `Stopping`; otherwise the socket's next read is
/// asked for and the actor takes its next message.
fn wait_for_input(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  case watch.next_unheld_end(running.watches), running.stopping {
    Ok(#(watch, watches)), _ ->
      take_next(
        connection:,
        running: Running(..running, watches:),
        event: step.WatchEnded(watch:, end: step.Crashed),
      )
    Error(Nil), Some(deadline_ms) ->
      take_next(
        connection:,
        running: Running(..running, stopping: None),
        event: Stopping(deadline_ms:),
      )
    Error(Nil), None ->
      case running.socket_closed {
        True -> keep_open(connection:, running:)
        False ->
          case armed(running) {
            Ok(running) -> keep_open(connection:, running:)
            Error(failure) ->
              take_next(connection:, running:, event: arm_failed(failure))
          }
      }
  }
}

/// The running with its socket armed for the next message, unless an arm is out already.
fn armed(
  running: Running(state, request),
) -> Result(Running(state, request), ArmFailure) {
  case running.armed {
    True -> Ok(running)
    False ->
      read_once(running.socket)
      |> result.map(fn(_) { Running(..running, armed: True) })
  }
}

/// Whether the input is the socket's close or failure to read, after which the socket is read
/// no more.
fn closed_the_socket(
  event event: Event(ConnectionEvent(message, answer)),
) -> Bool {
  case event {
    OwnEvent(step.PeerClosed) | OwnEvent(ReadFailed(..)) -> True
    OwnEvent(Accepted(..))
    | OwnEvent(step.Read(..))
    | OwnEvent(Answered(..))
    | OwnEvent(step.TimerFired(..))
    | OwnEvent(WriteFailed(..))
    | OwnEvent(step.Woken(..))
    | step.WatchEnded(..)
    | Stopping(..) -> False
  }
}

/// Makes an ask through the settings' directory, whose reply sends the answer
/// to the connection's answers subject tagged with the ask's reference, and
/// waits for its outcome (genesis_prime/platform/step/asking).
fn make_ask(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  ask ask: Ask(request),
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  let deadline =
    asking.real_deadline(taken_ms: running.taken_ms, at: running.at, ask:)
  let request = case running.wire {
    Some(wire) -> connection.settings.recorded(ask.request, wire)
    None -> ask.request
  }
  let started =
    asking.start(
      directory: connection.settings.directory,
      request:,
      deadline:,
      answers: connection.answers,
    )
  case started {
    asking.Decided(outcome:) ->
      take_next(
        connection:,
        running:,
        event: OwnEvent(Answered(ask: ask.ask, outcome:)),
      )
    asking.Waiting(tag:, target:) ->
      wait_for_answer(connection:, running:, ask:, tag:, target:, deadline:)
  }
}

/// The running with its socket armed for the length of an ask. Only an armed socket sees the
/// peer's close: its port queues `tcp_closed` and closes itself (gen_tcp's `exit_on_close`, on by
/// default), so the next write fails as closed. The wait selects only the answer, the target's
/// end and the parent's exit, so the `tcp_closed` message stays in the mailbox until the ask
/// ends. A connection that holds many frames from one read (each asking in turn) therefore ends
/// at the first write after the close, not after the last frame; frames that write nothing do not
/// end it, and the close is taken as input only when the rule waits for it. A failed arm is left
/// for the next `wait_for_input`, which takes it as the rule's input.
fn watching_the_socket(
  running: Running(state, request),
) -> Running(state, request) {
  case running.socket_closed {
    True -> running
    False -> result.unwrap(armed(running), or: running)
  }
}

/// Waits for the ask's outcome until the deadline on the node's own clock. An ask
/// that ends without an answer, by its deadline or the server's stop, is kept by
/// its tag until the target answers or ends. A wait on a worker outlasts the parent's
/// exit by the stop budget (`stop_budget_ms`), so an answer that comes after the exit is
/// taken. The stop the wait took, whatever it ended with, is kept as `stopping`, its
/// deadline counted from when the wait took the exit and read on the clock of the
/// outcome's input. An exit the wait did not take stays in the mailbox, where the shell takes it
/// as it takes any exit.
fn wait_for_answer(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  ask ask: Ask(request),
  tag tag: Reference,
  target target: asking.Target,
  deadline deadline: Deadline,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  let running = watching_the_socket(running)
  let asking.Finished(waited:, kept:, stop:) =
    asking.wait(
      answers: connection.answers,
      tag:,
      target:,
      parent: connection.parent,
      kept: running.kept,
      deadline:,
      stop_allowance_ms: stop_budget_ms(connection.settings),
    )
  let outcome = asking.outcome(waited)
  let known =
    running.script.clock(
      wire_recording.Answered(outcome: wire_recording.outcome_taken(outcome:)),
    )
  let stopping = case stop {
    Some(node_ms) ->
      Some(asking.input_time_ms(
        node_ms:,
        taken_ms: running.script.node_monotonic_ms(known),
        at: known,
      ))
    None -> running.stopping
  }
  let running = Running(..running, kept:, stopping:)
  take(
    connection:,
    running:,
    now: known,
    event: OwnEvent(Answered(ask: ask.ask, outcome:)),
    recorded: True,
  )
}

/// The one end of a connection that was open: closes the socket, ends the
/// recording (the closing line, which names `by`, the side that ended it: the
/// client when the step that stopped took the socket's close, the server
/// otherwise) and lets the actor stop normally. Every stop of an open
/// connection goes through it: the rule's `Stop`, also after a write that
/// failed. A crash does not: the process ends with its reason, the socket
/// closes with it, and the recording has no closing line, so it never replays.
fn stop(
  running running: Running(state, request),
  by by: Side,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  close(running.socket)
  finish_recording(wire: running.wire, by:)
  actor.stop()
}

/// Closes the recording of a connection that is stopping, with the side that closed it. A
/// recording that cannot be closed is logged, since the process ends either way.
fn finish_recording(wire wire: Option(Writer), by by: Side) -> Nil {
  case wire {
    None -> Nil
    Some(wire) ->
      case writer.closed(wire, by:) {
        Ok(_sequence) -> Nil
        Error(writer.Closed) -> Nil
        Error(writer.Failed(error:)) ->
          runtime.log(
            LogError,
            "the wire recording could not be finished: "
              <> recorder.describe(error),
            step.no_one,
          )
      }
  }
}

/// Records the failed send of a write after the rule's `Stop` as the input `WriteFailed`, the
/// recording's mark for bytes the socket refused (the rule takes no input after its `Stop`, so
/// the line is the only trace).
fn mark_failed_write(
  running running: Running(state, request),
  failure failure: SocketFailure,
) -> Nil {
  case running.wire {
    None -> Nil
    Some(wire) -> {
      let event = OwnEvent(WriteFailed(failure:))
      case
        writer.taken(
          wire,
          at: running.script.clock(wire_input(event)),
          input: wire_input(event),
        )
      {
        Ok(_sequence) -> Nil
        Error(unwritten) -> unwritten_ends(running.socket, unwritten)
      }
    }
  }
}

/// Ends the connection as `wire_recording_failed` does for a line its own writer did not append;
/// a connection closes its recording only as it stops, so one closed already is a bug.
fn unwritten_ends(socket: ClientSocket, unwritten: writer.Unwritten) -> a {
  case unwritten {
    writer.Failed(error:) -> wire_recording_failed(socket, error)
    writer.Closed -> {
      close(socket)
      panic as "a connection's recording is closed only as it stops"
    }
  }
}

/// Ends the connection before its input is taken or the next effect carried
/// out, since the socket's read or write could not be recorded.
fn wire_recording_failed(socket: ClientSocket, error: WriteError) -> a {
  runtime.log_wire_recording_failure(error)
  close(socket)
  panic as "a connection's wire recording could not be written"
}

/// Continues with the connection open.
fn keep_open(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  actor.continue(Connection(..connection, status: Open(running:)))
}

/// Takes a timer's firing as `TimerFired` when its reference is the current
/// start's of that id, and forgets the timer; a stale one is dropped.
fn timer_elapsed(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  timer timer: TimerId,
  reference reference: Reference,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  case timer_book.fired(timers: running.timers, timer:, reference:) {
    Ok(timers) ->
      take_next(
        connection:,
        running: Running(..running, timers:),
        event: OwnEvent(step.TimerFired(timer:)),
      )
    Error(Nil) -> keep_open(connection:, running:)
  }
}

/// Takes the end of a monitored process: a kept ask's target only drops the
/// ask's tag, a watch's target is the rule's `WatchEnded`, and the DOWN of a
/// monitor the shell holds under neither is dropped.
fn ended(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  down down: process.Down,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  let monitor = runtime.down_monitor(down)
  case asking.ended(kept: running.kept, monitor:) {
    Ok(kept) -> keep_open(connection:, running: Running(..running, kept:))
    Error(Nil) ->
      case watch.ended(watches: running.watches, monitor:) {
        Ok(#(watch, watches)) ->
          take_next(
            connection:,
            running: Running(..running, watches:),
            event: step.WatchEnded(
              watch:,
              end: runtime.end_kind(runtime.down_reason(down)),
            ),
          )
        Error(Nil) -> keep_open(connection:, running:)
      }
  }
}

/// Drops the answer of a kept ask, which gives the rule no input, with the
/// ask's monitor; the answer of no kept ask is dropped as it is.
fn late_answer(
  connection connection: Connection(settings, state, message, answer, request),
  running running: Running(state, request),
  tag tag: Reference,
) -> actor.Next(
  Connection(settings, state, message, answer, request),
  Mail(message, answer),
) {
  keep_open(
    connection:,
    running: Running(
      ..running,
      kept: asking.drop_late(kept: running.kept, tag:),
    ),
  )
}

/// The deadline a stopping rule is given: the stop budget from when the shell
/// takes the exit. An exit that waited behind a longer step is counted from
/// when it is taken, so Ranch, which counts from when it sent the stop, may
/// kill the process first.
fn stop_deadline(
  now: step.Now,
  settings: Settings(settings, state, message, answer, request),
) -> Int {
  now.monotonic_ms + stop_budget_ms(settings)
}

/// How long a connection has once it takes the server's exit: the shutdown time less
/// the send deadline, which covers a write the shell was in when the exit arrived (a
/// write waits at most the send deadline before its socket closes).
fn stop_budget_ms(
  settings: Settings(settings, state, message, answer, request),
) -> Int {
  settings.shutdown_ms - settings.send_deadline_ms
}

/// What `erlang:process_flag` sets: where a process keeps its waiting
/// messages.
type ProcessFlag {
  MessageQueueData
}

/// Where a process keeps its waiting messages: outside its heap, which the
/// garbage collector then does not scan each time a message waits.
type QueueLocation {
  OffHeap
}

/// The flag's value before it was set, which the shell does not read.
type PreviousQueueLocation

/// Sets the flag and gives its old value.
@external(erlang, "erlang", "process_flag")
fn process_flag(
  flag: ProcessFlag,
  location: QueueLocation,
) -> PreviousQueueLocation

@external(erlang, "genesis_prime_connection_shell_ffi", "handshake")
fn handshake(
  ranch_ref: RanchRef,
  send_deadline_ms: Int,
  read_limit: Int,
) -> Result(ClientSocket, HandshakeFailure)

@external(erlang, "genesis_prime_connection_shell_ffi", "peer")
fn peer(socket: ClientSocket) -> step.Peer

@external(erlang, "genesis_prime_connection_shell_ffi", "read_once")
fn read_once(socket: ClientSocket) -> Result(Nil, ArmFailure)

/// What the shell leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Server stop",
      missing: "a later ask of a chain once the stop is noted: a step that ends in an ask after the stop gets no call to the directory, so the map's leave after a camp's save is not asked and only the ask that was out when the stop came is waited for",
    ),
  ]
}

/// The input the rule takes for a failed arm: a close the peer made while the
/// socket was armed is a `PeerClosed`, as if the shell had taken its message.
fn arm_failed(failure: ArmFailure) -> Event(ConnectionEvent(message, answer)) {
  case failure {
    ClosedWhileArming -> OwnEvent(step.PeerClosed)
    FailedWhileArming(failure:) -> OwnEvent(ReadFailed(failure:))
  }
}

@external(erlang, "genesis_prime_connection_shell_ffi", "send")
fn send(socket: ClientSocket, bytes: BitArray) -> Result(Nil, SocketFailure)

@external(erlang, "genesis_prime_connection_shell_ffi", "socket_message")
fn socket_message(sent: Dynamic) -> SocketMessage

@external(erlang, "genesis_prime_connection_shell_ffi", "close")
fn close(socket: ClientSocket) -> Nil
