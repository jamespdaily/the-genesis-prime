//// A named pipe in place of the health file, to hold the sampler inside its truncating open: a
//// write-only open of a pipe waits for a reader. A test swaps the file for the pipe, waits by
//// event until the sampler is inside the native call, and releases the pipe by a read-only
//// open, whose read to the end gives the bytes the sampler wrote. A guardian that watches the
//// test lets a call still blocked go and removes the pipe when the test ends first, so a failed
//// test leaves no thread waiting on it.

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

/// Waits until the process is blocked inside the native open (its current function is `prim_file:open_nif/2`
/// and it is running), which a truncating open of a pipe with no reader is. A process earlier in the call, in
/// Erlang code or queued for a dirty IO thread, is not inside it: a kill stops it there.
pub fn wait_until_inside_the_call(sampler: Pid) -> Nil {
  event_wait.until("the sampler is inside the native file call", fn() {
    in_the_open(sampler)
  })
}

@external(erlang, "slot_pipe_ffi", "in_the_open")
fn in_the_open(pid: Pid) -> Bool

/// A read-only open of the pipe, held until `drain`.
pub type Reader

/// Opens the pipe read-only. Not built yet.
pub fn open_reader(pipe: Pipe) -> Reader {
  let _ = pipe
  panic as "slot_pipe.open_reader is a stub"
}

/// Opens the pipe read-only without waiting for a writer. Not built yet.
pub fn open_reader_that_waits_for_no_writer(pipe: Pipe) -> Reader {
  let _ = pipe
  panic as "slot_pipe.open_reader_that_waits_for_no_writer is a stub"
}

/// Reads to the end and closes. Not built yet.
pub fn drain(reader: Reader) -> BitArray {
  let _ = reader
  panic as "slot_pipe.drain is a stub"
}

/// Releases the pipe by a read-only open and reads to its end: the bytes the blocked call wrote,
/// empty when it wrote nothing.
pub fn release(pipe: Pipe) -> BitArray {
  release_path(pipe.path)
}

@external(erlang, "slot_pipe_ffi", "release")
fn release_path(path: String) -> BitArray

/// Removes the pipe, so the next write makes a regular file.
pub fn remove(pipe: Pipe) -> Nil {
  remove_path(pipe.path)
}

@external(erlang, "slot_pipe_ffi", "remove")
fn remove_path(path: String) -> Nil
