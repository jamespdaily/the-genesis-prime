//// The one writer of a recorded connection's file, for every shell of the player (the Design of
//// #1483, D5, and the 9a review's finding 1). A player has two shells once the unit is a
//// process, and both write lines of one file: each line's sequence must grow down the file
//// (`wire_recording.read` refuses one that does not), and two shells that each took a sequence
//// from `runtime.unique_id` and appended after could write them out of order. This actor takes
//// the sequence and appends the line in one handler, so the order it takes the lines is the
//// file's order and it is the file's one owner.
////
//// ```
//// the link's shell, at its start, when GENESIS_RECORD_DIR is set:
////   recorder.open_if (file and header) ─▶ writer.start(file) ─▶ Writer
//// a shell of the player:  taken(at, input) | sent(bytes) | closed(by)  ─ call ─▶ writer ─▶ appended, its sequence
//// the unit's shell finds the writer by its connection's accept ordinal: `Recorders`
//// ```
////
//// - **Started only when recording is on**: a connection with no recorder has no writer and
////   no shell pays for one.
//// - **A temporary child of the writer supervisor** (a factory supervisor under the server's
////   tree, `service.temporary_factory`), started by the link's shell with its own pid as the
////   owner. The writer monitors the owner: when the owning connection ends, with or without
////   calling `closed`, the writer ends after the commands already in its mailbox, so a crashed
////   connection leaves no writer behind. A file whose connection crashed has no closing line
////   (`wire_recording.read` calls it `Cut`; the live view reads it as far as it goes).
//// - **Unit writes outstanding when the owner dies**: a call the unit's shell made before the
////   owner's DOWN reached the writer is written; one made after finds no writer (the call fails)
////   and the shell treats it as a failed recorder: one error line, no more lines, and the unit
////   goes on (it ends by its own watch on the connection).
//// - **Each call returns the line's sequence**, allocated in the writer's handler, so a shell
////   takes the sequence before it gives the bytes to its socket, as the link's shell does now.
//// - **A writer that fails ends the recording and no shell**: the first line it cannot write
////   is logged once, and every later call answers `Error(WriteError)` and writes nothing; no
////   shell is linked to the writer, so its end never ends one.

import genesis_prime/service
import genesis_prime/step.{type Now}
import genesis_prime/wire_recording.{type Input, type Side}
import genesis_prime/wire_recording/recorder.{
  type WireWriter, type WriteError, WriteError,
}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/option.{type Option}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}

/// The open recording of one connection: the address of the actor that owns its file, and the
/// file's path for the errors it answers.
pub type Writer {
  Writer(commands: Subject(Command), path: String)
}

/// What a shell asks the writer, each answered with the line's sequence: the writer's own
/// protocol, which only this module sends.
pub type Command {
  Take(at: Now, input: Input, reply: Subject(Result(Int, WriteError)))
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

/// The actor of one writer: it monitors `owner` and appends the lines it is asked to, each with
/// the next sequence.
fn start_actor(
  start _start: WriterStart,
) -> actor.StartResult(Subject(Command)) {
  Error(actor.InitFailed("the writer is not built"))
}

/// Starts the writer of the recording `recorder.open_if` made under the supervisor, owned by the
/// calling process, which is the link's shell: a writer that dies ends the recording and no
/// shell, and the owner's end ends the writer.
pub fn start(
  supervisor supervisor: Name(WriterSupervisor),
  wire wire: WireWriter,
) -> Result(Writer, WriteError) {
  case
    service.start_child(
      supervisor:,
      argument: WriterStart(wire:, owner: process.self()),
    )
  {
    Ok(started) ->
      Ok(Writer(commands: started.data, path: recorder.path(wire:)))
    Error(error) ->
      Error(WriteError(
        path: recorder.path(wire:),
        reason: service.describe_start_child_error(error),
      ))
  }
}

/// Appends the line of an input a shell of the player is taking, at `at`; the line's sequence.
pub fn taken(
  writer writer: Writer,
  at _at: Now,
  input _input: Input,
) -> Result(Int, WriteError) {
  Error(WriteError(path: writer.path, reason: "the writer is not built"))
}

/// Appends the line of bytes the socket is about to take from the link's shell; the line's
/// sequence.
pub fn sent(
  writer writer: Writer,
  bytes _bytes: BitArray,
) -> Result(Int, WriteError) {
  Error(WriteError(path: writer.path, reason: "the writer is not built"))
}

/// Appends the closing line, naming the side that ended the connection, and stops the writer;
/// the line's sequence.
pub fn closed(writer writer: Writer, by _by: Side) -> Result(Int, WriteError) {
  Error(WriteError(path: writer.path, reason: "the writer is not built"))
}
