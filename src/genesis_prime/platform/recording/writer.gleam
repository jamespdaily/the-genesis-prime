//// The one writer of a recorded connection's file, for every shell of the player (the Design of
//// #1483, D5, and the 9a review's finding 1). A player has two shells once the unit is a
//// process, and both write lines of one file: each line's sequence must grow down the file
//// (`wire_recording.read` refuses one that does not), and two shells that each took a sequence
//// from `runtime.unique_id` and appended after could write them out of order. This actor takes
//// the sequence and appends the line in one handler, so the order it takes the lines is the
//// file's order and it is the file's one owner.
////
//// ```
//// a shell that holds a Writer:  taken(at, input) | sent(bytes) | closed(by)  ─ call ─▶ writer ─▶ appended, its sequence
//// ```
////
//// The connection's shell starts the writer when its connection is recorded and keeps it; every
//// join it sends carries it (`map/message.Join`, copied into `unit/start.UnitLaunch`), and the
//// unit's shell writes the unstamped inputs it takes through it, named by its rule, before the
//// rule's step.
////
//// - **For a recorded connection only**: a connection with no recorder has no writer and
////   no shell pays for one.
//// - **A temporary child of the writer supervisor** (a factory supervisor under the server's
////   tree, `service.temporary_factory`), started by the shell that owns it, with its own pid as
////   the owner. The writer monitors the owner: when the owning connection ends, with or without
////   calling `closed`, the writer ends after the commands already in its mailbox, so a crashed
////   connection leaves no writer behind. A file whose connection crashed has no closing line
////   (`wire_recording.read` calls it `Cut`; the live view reads it as far as it goes).
//// - **Unit writes outstanding when the owner dies**: a call the unit's shell made before the
////   owner's DOWN reached the writer is written; one made after finds no writer, a failed
////   recording whose connection is gone: it logs nothing, and the unit goes on (it ends by its
////   own watch on the connection).
//// - **Each call returns the line's sequence**, allocated in the writer's handler, so a shell
////   takes the sequence before it gives the bytes to its socket.
//// - **Closed and failed are told apart** (`Unwritten`). After `closed` the writer stays until
////   its owner ends and answers `Closed` to every later call: a unit's input after a clean close
////   is dropped and is no fault. A failed recording (a line the file refused, a writer that
////   ended or gave no answer in time) never gets a closing line.
//// - **A failure ends the recording and its connection**: the first line the file refuses is
////   logged once, and every later call answers `Failed` and writes nothing. A call that fails
////   tells the owner's shell at once (`start`'s `failed`), which ends its connection as for its
////   own failed write; no shell is linked to the writer, so its end never ends one.
//// - **A late answer is never delivered**: a call waits on an alias that it gives up when its
////   wait ends, so an answer that comes after `answer_ms` is dropped by the runtime and no shell
////   takes it for a stray message. The writer still writes that line.

import genesis_prime/platform/recording/recorder.{
  type WireRecorder, type WireWriter, type WriteError, WriteError,
}
import genesis_prime/platform/recording/wire_recording.{type Input, type Side}
import genesis_prime/platform/service/service
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{type Now}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}

/// The open recording of one connection: the address of the actor that owns its file, the
/// file's path for the errors it answers, and how long a call waits for the actor's answer. Only
/// this module makes one, so a shell reaches the file through `taken`, `sent` and `closed`.
pub opaque type Writer {
  Writer(
    commands: Subject(Command),
    path: String,
    answer_ms: Int,
    failed: fn(WriteError) -> Nil,
  )
}

/// Where and how a listener's connections are recorded: the recorder that makes each file, the
/// writer supervisor that starts the file's writer, and how long a call waits for the writer's
/// answer. A connection shell that holds one records through a writer.
pub type Records {
  Records(
    recorder: WireRecorder,
    writers: Name(WriterSupervisor),
    answer_ms: Int,
  )
}

/// Why a line was not appended, as a shell that asked must tell the two apart: the recording was
/// closed cleanly by its connection, so a line that comes after the close is dropped and is no
/// fault; or the recording failed (a write the file refused, a writer that ended or gave no
/// answer in time) and has no closing line.
pub type Unwritten {
  Closed
  Failed(error: WriteError)
}

/// What a shell asks the writer, each answered with the line's sequence: the writer's own
/// protocol, which only this module sends.
pub opaque type Command {
  Take(
    shell: Option(String),
    at: Now,
    input: Input,
    reply: Subject(Result(Int, Unwritten)),
  )
  Send(bytes: BitArray, reply: Subject(Result(Int, Unwritten)))
  Close(by: Side, reply: Subject(Result(Int, Unwritten)))
}

/// What the writer supervisor starts a writer with: the open recording the recorder made and
/// the process that owns it, whose end ends the writer.
pub type WriterStart {
  WriterStart(wire: WireWriter, owner: Pid)
}

/// The writer supervisor's messages.
pub type WriterSupervisor =
  factory_supervisor.Message(WriterStart, Subject(Command))

/// The writer supervisor, named, whose children are writers started by `start_actor`, each
/// temporary and given `shutdown_ms` to stop.
pub fn supervisor(
  name name: Name(WriterSupervisor),
  shutdown_ms shutdown_ms: Int,
) -> ChildSpecification(
  factory_supervisor.Supervisor(WriterStart, Subject(Command)),
) {
  service.temporary_factory(name:, shutdown_ms:, start: start_actor)
}

/// What the writer's actor takes: a shell's command, or the end of the owner.
type Message {
  Commanded(command: Command)
  OwnerEnded
}

/// What the writer holds: the open recording, and how far it is.
type State {
  State(wire: WireWriter, recording: Recording)
}

/// How far a recording is: open, closed by its connection, or failed with its first failure,
/// after which it writes nothing.
type Recording {
  Open
  ClosedByConnection
  Broken(error: WriteError)
}

/// The actor of one writer: it monitors `owner` and appends the lines it is asked to, each with
/// the next sequence.
fn start_actor(
  start start: WriterStart,
) -> actor.StartResult(Subject(Command)) {
  actor.new_with_initialiser(5000, fn(_subject: Subject(Message)) {
    let commands = process.new_subject()
    let owner = process.monitor(start.owner)
    let selector =
      process.new_selector()
      |> process.select_map(commands, Commanded)
      |> process.select_specific_monitor(owner, fn(_down) { OwnerEnded })
    Ok(
      actor.initialised(State(wire: start.wire, recording: Open))
      |> actor.selecting(selector)
      |> actor.returning(commands),
    )
  })
  |> actor.on_message(handle)
  |> actor.start
}

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  case message {
    OwnerEnded -> actor.stop()
    Commanded(Take(shell:, at:, input:, reply:)) ->
      actor.continue(
        appended(state:, reply:, write: fn(sequence) {
          recorder.taken(
            writer: Some(state.wire),
            sequence:,
            shell:,
            at:,
            input:,
          )
        }),
      )
    Commanded(Send(bytes:, reply:)) ->
      actor.continue(
        appended(state:, reply:, write: fn(sequence) {
          recorder.sent(writer: Some(state.wire), sequence:, bytes:)
        }),
      )
    Commanded(Close(by:, reply:)) ->
      actor.continue(
        appended(state:, reply:, write: fn(sequence) {
          recorder.close_if(writer: Some(state.wire), sequence:, by:)
        })
        |> closed_if_open(was: state),
      )
  }
}

/// The state after a close: closed when the recording was open and its closing line was
/// written, else as `appended` left it.
fn closed_if_open(after after: State, was before: State) -> State {
  case before.recording, after.recording {
    Open, Open -> State(..after, recording: ClosedByConnection)
    Open, ClosedByConnection
    | Open, Broken(..)
    | ClosedByConnection, _
    | Broken(..), _
    -> after
  }
}

/// Answers `reply` with the sequence of the line `write` appended, taken here so the order the
/// writer takes lines is the file's order. A closed recording answers `Closed`. The first failure
/// is logged once and kept: every later line answers it and writes nothing.
fn appended(
  state state: State,
  reply reply: Subject(Result(Int, Unwritten)),
  write write: fn(Int) -> Result(Nil, WriteError),
) -> State {
  case state.recording {
    ClosedByConnection -> {
      process.send(reply, Error(Closed))
      state
    }
    Broken(error:) -> {
      process.send(reply, Error(Failed(error)))
      state
    }
    Open -> {
      let sequence = runtime.unique_id()
      case write(sequence) {
        Ok(Nil) -> {
          process.send(reply, Ok(sequence))
          state
        }
        Error(error) -> {
          runtime.log_wire_recording_failure(error)
          process.send(reply, Error(Failed(error)))
          State(..state, recording: Broken(error))
        }
      }
    }
  }
}

/// Starts the writer of the recording `recorder.open_if` made under the supervisor, owned by the
/// calling process, which is the shell that records: a writer that dies ends the recording and no
/// shell, and the owner's end ends the writer. A call to it waits `answer_ms` for the answer.
pub fn start(
  supervisor supervisor: Name(WriterSupervisor),
  wire wire: WireWriter,
  answer_ms answer_ms: Int,
  failed failed: fn(WriteError) -> Nil,
) -> Result(Writer, WriteError) {
  case
    service.start_child(
      supervisor:,
      argument: WriterStart(wire:, owner: process.self()),
    )
  {
    Ok(started) ->
      Ok(Writer(
        commands: started.data,
        path: recorder.path(wire:),
        answer_ms:,
        failed:,
      ))
    Error(error) ->
      Error(WriteError(
        path: recorder.path(wire:),
        reason: service.describe_start_child_error(error),
      ))
  }
}

/// Appends the line of an input the connection's own shell is taking, at `at`; the line's
/// sequence.
pub fn taken(
  writer writer: Writer,
  at at: Now,
  input input: Input,
) -> Result(Int, Unwritten) {
  asked(writer:, command: fn(reply) { Take(shell: None, at:, input:, reply:) })
}

/// Appends the line of an input another shell of the player (the unit's) is taking, at `at`,
/// named by `shell`; the line's sequence.
pub fn taken_by(
  writer writer: Writer,
  shell shell: String,
  at at: Now,
  input input: Input,
) -> Result(Int, Unwritten) {
  asked(writer:, command: fn(reply) {
    Take(shell: Some(shell), at:, input:, reply:)
  })
}

/// Appends the line of bytes the socket is about to take from the link's shell; the line's
/// sequence.
pub fn sent(
  writer writer: Writer,
  bytes bytes: BitArray,
) -> Result(Int, Unwritten) {
  asked(writer:, command: fn(reply) { Send(bytes:, reply:) })
}

/// Appends the closing line, naming the side that ended the connection; the line's sequence. The
/// writer then answers `Closed` to every call until its owner ends.
pub fn closed(writer writer: Writer, by by: Side) -> Result(Int, Unwritten) {
  asked(writer:, command: fn(reply) { Close(by:, reply:) })
}

/// The writer's process, for a test that ends or holds it; `Error(Nil)` when it has ended.
pub fn process(writer writer: Writer) -> Result(Pid, Nil) {
  process.subject_owner(writer.commands)
}

/// Sends the writer the command and waits `answer_ms` for its answer, or for the writer's end:
/// a writer that has ended (its owner ended, or it was killed) answers `Failed`, and so does one
/// that is alive and gives no answer in time (stuck on a disk write), so a shell that calls it is
/// never taken down with it and never waits on it for ever. A failure tells the owner's shell
/// (`failed`) before it is returned.
fn asked(
  writer writer: Writer,
  command command: fn(Subject(Result(Int, Unwritten))) -> Command,
) -> Result(Int, Unwritten) {
  let answer = case process.subject_owner(writer.commands) {
    Error(Nil) -> Error(ended(writer:))
    Ok(pid) -> {
      let monitor = process.monitor(pid)
      let #(reply, alias) = aliased_reply()
      process.send(writer.commands, command(reply))
      let heard =
        process.new_selector()
        |> process.select_map(reply, Ok)
        |> process.select_specific_monitor(monitor, fn(_down) {
          Error(ended(writer:))
        })
        |> process.selector_receive(within: writer.answer_ms)
      process.demonitor_process(monitor)
      give_up(alias:)
      case heard {
        Ok(Ok(answered)) -> answered
        Ok(Error(unwritten)) -> Error(unwritten)
        Error(Nil) -> Error(unanswered(writer:))
      }
    }
  }
  case answer {
    Error(Failed(error:)) -> writer.failed(error)
    Ok(_) | Error(Closed) -> Nil
  }
  answer
}

fn ended(writer writer: Writer) -> Unwritten {
  Failed(WriteError(path: writer.path, reason: "the writer has ended"))
}

fn unanswered(writer writer: Writer) -> Unwritten {
  Failed(WriteError(
    path: writer.path,
    reason: "the writer gave no answer in time",
  ))
}

/// What a call's answer is sent to: the runtime delivers it to the caller until it is given up.
type Alias

/// A subject whose messages reach the calling process through an alias, and the alias.
@external(erlang, "genesis_prime_writer_ffi", "aliased_reply")
fn aliased_reply() -> #(Subject(reply), Alias)

/// Ends the alias: a message sent to it after is dropped by the runtime.
@external(erlang, "genesis_prime_writer_ffi", "give_up")
fn give_up(alias alias: Alias) -> Nil
