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
//// Gap: no shell starts a writer. Only the writer supervisor of the server's tree uses this
//// module, so a connection's shell records its own lines through `recorder`, and the unit's
//// inputs are not recorded. `Recorders`, which would give a unit's shell its connection's writer,
//// has no caller either.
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
////   owner's DOWN reached the writer is written; one made after finds no writer (the call fails)
////   and the shell treats it as a failed recorder: one error line, no more lines, and the unit
////   goes on (it ends by its own watch on the connection).
//// - **Each call returns the line's sequence**, allocated in the writer's handler, so a shell
////   takes the sequence before it gives the bytes to its socket.
//// - **A writer that fails ends the recording and no shell**: the first line it cannot write
////   is logged once, and every later call answers `Error(WriteError)` and writes nothing; no
////   shell is linked to the writer, so its end never ends one.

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
import gleam/result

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
    reply: Subject(Result(Int, WriteError)),
  )
  Send(bytes: BitArray, reply: Subject(Result(Int, WriteError)))
  Close(by: Side, reply: Subject(Result(Int, WriteError)))
}

/// Where a unit's shell finds the writer of its player's file, by the accept ordinal of the
/// connection: `None` when the connection is not recorded. A replay and a server without a
/// recorder give `None`.
pub type Recorders =
  fn(Int) -> Option(Writer)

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

/// What the writer holds: the open recording, and the first failure to write, after which it
/// writes nothing.
type State {
  State(wire: WireWriter, failed: Option(WriteError))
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
      actor.initialised(State(wire: start.wire, failed: None))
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
          case shell {
            None ->
              recorder.taken(writer: Some(state.wire), sequence:, at:, input:)
            Some(shell) ->
              recorder.taken_by(
                writer: Some(state.wire),
                sequence:,
                shell:,
                at:,
                input:,
              )
          }
        }),
      )
    Commanded(Send(bytes:, reply:)) ->
      actor.continue(
        appended(state:, reply:, write: fn(sequence) {
          recorder.sent(writer: Some(state.wire), sequence:, bytes:)
        }),
      )
    Commanded(Close(by:, reply:)) -> {
      let _closed =
        appended(state:, reply:, write: fn(sequence) {
          recorder.close_if(writer: Some(state.wire), sequence:, by:)
        })
      actor.stop()
    }
  }
}

/// Answers `reply` with the sequence of the line `write` appended, taken here so the order the
/// writer takes lines is the file's order. The first failure is logged once and kept: every
/// later line answers it and writes nothing.
fn appended(
  state state: State,
  reply reply: Subject(Result(Int, WriteError)),
  write write: fn(Int) -> Result(Nil, WriteError),
) -> State {
  case state.failed {
    Some(error) -> {
      process.send(reply, Error(error))
      state
    }
    None -> {
      let sequence = runtime.unique_id()
      case write(sequence) {
        Ok(Nil) -> {
          process.send(reply, Ok(sequence))
          state
        }
        Error(error) -> {
          runtime.log_wire_recording_failure(error)
          process.send(reply, Error(error))
          State(..state, failed: Some(error))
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

/// Appends the closing line, naming the side that ended the connection, and stops the writer;
/// the line's sequence.
pub fn closed(writer writer: Writer, by by: Side) -> Result(Int, Unwritten) {
  asked(writer:, command: fn(reply) { Close(by:, reply:) })
}

/// The writer's process, for a test that ends or holds it; `Error(Nil)` when it has ended.
pub fn process(writer writer: Writer) -> Result(Pid, Nil) {
  process.subject_owner(writer.commands)
}

/// Sends the writer the command and waits `answer_ms` for its answer, or for the writer's end:
/// a writer that has ended (its owner ended before this call reached it) answers `Error`, and so
/// does one that is alive and gives no answer in time (stuck on a disk write), so a shell that
/// calls it is never taken down with it and never waits on it for ever.
///
/// Gap: an answer that comes after `answer_ms` stays in the caller's mailbox, which nothing
/// selects, while the writer still writes that line.
fn asked(
  writer writer: Writer,
  command command: fn(Subject(Result(Int, WriteError))) -> Command,
) -> Result(Int, Unwritten) {
  let ended =
    Error(Failed(WriteError(path: writer.path, reason: "the writer has ended")))
  let unanswered =
    Error(
      Failed(WriteError(
        path: writer.path,
        reason: "the writer gave no answer in time",
      )),
    )
  case process.subject_owner(writer.commands) {
    Error(Nil) -> ended
    Ok(pid) -> {
      let monitor = process.monitor(pid)
      let reply = process.new_subject()
      process.send(writer.commands, command(reply))
      let answer =
        process.new_selector()
        |> process.select_map(reply, Ok)
        |> process.select_specific_monitor(monitor, fn(_down) { Error(ended) })
        |> process.selector_receive(within: writer.answer_ms)
      process.demonitor_process(monitor)
      case answer {
        Ok(Ok(answered)) -> result.map_error(answered, Failed)
        Ok(Error(ended)) -> ended
        Error(Nil) -> unanswered
      }
    }
  }
}
