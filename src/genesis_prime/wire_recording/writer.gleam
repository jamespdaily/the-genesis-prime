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
//// - **Each call returns the line's sequence**, allocated in the writer's handler, so a shell
////   takes the sequence before it gives the bytes to its socket, as the link's shell does now.
//// - **A writer that fails ends the recording and no shell**: the first line it cannot write
////   is logged once, and every later call answers `Error(WriteError)` and writes nothing; no
////   shell is linked to the writer, so its end never ends one.

import genesis_prime/step.{type Now}
import genesis_prime/wire_recording.{type Input, type Side}
import genesis_prime/wire_recording/recorder.{type WriteError}
import gleam/erlang/process.{type Subject}
import gleam/option.{type Option}

/// The open recording of one connection: the address of the actor that owns its file.
pub type Writer {
  Writer(commands: Subject(Command))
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

/// Starts the writer of the recording `recorder.open_if` made at `path`, unlinked from its
/// caller, so a writer that dies ends the recording and no shell.
pub fn start(path _path: String) -> Result(Writer, WriteError) {
  panic as "shape: the writer is an unlinked actor over the recorder's functions"
}

/// Appends the line of an input a shell of the player is taking, at `at`; the line's sequence.
pub fn taken(
  writer _writer: Writer,
  at _at: Now,
  input _input: Input,
) -> Result(Int, WriteError) {
  panic as "shape: a line is appended in the writer's handler with its own sequence"
}

/// Appends the line of bytes the socket is about to take from the link's shell; the line's
/// sequence.
pub fn sent(
  writer _writer: Writer,
  bytes _bytes: BitArray,
) -> Result(Int, WriteError) {
  panic as "shape: a line is appended in the writer's handler with its own sequence"
}

/// Appends the closing line, naming the side that ended the connection, and stops the writer;
/// the line's sequence.
pub fn closed(writer _writer: Writer, by _by: Side) -> Result(Int, WriteError) {
  panic as "shape: the closing line is appended, then the writer stops"
}
