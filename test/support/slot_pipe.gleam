//// A named pipe in place of the health file, to hold the sampler in its truncating open: a
//// write-only open of a pipe waits for a reader. A test swaps the file for the pipe, waits by
//// event until the sampler runs in the native open, and reads the pipe through a reader it opens
//// itself. A reader opened before the bytes are written keeps the pipe from ever being without
//// one, so a writer that comes and goes first cannot empty it. A guardian that watches the test
//// lets a call still blocked go and removes the pipe when the test ends first, so a failed test
//// leaves no thread waiting on it.

import gleam/erlang/process.{type Pid}
import support/event_wait

/// The path of the pipe.
pub opaque type Pipe {
  Pipe(path: String)
}

/// Replaces the regular file at `file` with a named pipe at the same path, and starts the guardian.
pub fn swap(file file: String) -> Pipe {
  guard(file)
  swap_file(file)
  Pipe(path: file)
}

@external(erlang, "slot_pipe_ffi", "swap")
fn swap_file(file: String) -> Nil

@external(erlang, "slot_pipe_ffi", "guard")
fn guard(file: String) -> Nil

/// Waits until the process runs in the native open (its current function is `prim_file:open_nif/2`
/// and it is running). The pipe has no reader then, so the call cannot return before a reader
/// opens. It does not tell that the native code has reached `open(2)`: a call stopped by a kill
/// at this point may or may not still do so. A process earlier in the call, in Erlang code or
/// queued for a dirty IO thread, is not in the native open.
pub fn wait_until_inside_the_call(sampler: Pid) -> Nil {
  event_wait.until("the sampler's process runs in the native open", fn() {
    in_the_open(sampler)
  })
}

@external(erlang, "slot_pipe_ffi", "in_the_open")
fn in_the_open(pid: Pid) -> Bool

/// A read-only open of the pipe, held until `drain`.
pub type Reader

/// Opens the pipe read-only and keeps it open. The open returns only once a writer has reached
/// `open(2)` on the pipe, which lets that blocked write-only open go, and waits for good when no
/// writer comes. A writer that comes later opens at once, because a reader exists.
pub fn open_reader(pipe: Pipe) -> Reader {
  open_reader_at(pipe.path)
}

@external(erlang, "slot_pipe_ffi", "open_reader")
fn open_reader_at(path: String) -> Reader

/// Opens the pipe read-only and keeps it open, without waiting for a writer: for a call that
/// was killed and may never reach `open(2)`. A call blocked in the open is let go, and one that
/// comes later opens at once, because a reader exists.
pub fn open_reader_that_waits_for_no_writer(pipe: Pipe) -> Reader {
  open_reader_that_waits_for_no_writer_at(pipe.path)
}

@external(erlang, "slot_pipe_ffi", "open_reader_that_waits_for_no_writer")
fn open_reader_that_waits_for_no_writer_at(path: String) -> Reader

/// Reads to the end of the pipe and closes the reader: every byte written while the reader was
/// open, in order, empty when none was. The end comes when no writer has the pipe open and none
/// of its bytes are left.
@external(erlang, "slot_pipe_ffi", "drain")
pub fn drain(reader: Reader) -> BitArray

/// Releases the pipe by a read-only open and reads to its end: the bytes the blocked call wrote,
/// empty when it wrote nothing. The read begins at once, so it ends when the writers that have
/// come have gone.
pub fn release(pipe: Pipe) -> BitArray {
  drain(open_reader(pipe))
}

/// Removes the pipe, so the next write makes a regular file.
pub fn remove(pipe: Pipe) -> Nil {
  remove_path(pipe.path)
}

@external(erlang, "slot_pipe_ffi", "remove")
fn remove_path(path: String) -> Nil
