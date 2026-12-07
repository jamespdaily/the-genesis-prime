//// The write of the look file (`genesis_prime/platform/health/look_file`) on a real folder: the
//// record goes to the fixed sibling `look.rec.tmp` and is renamed onto `look.rec`, so a reader
//// on the host never sees a cut file. The pipe test holds the write in the open of the sibling
//// (`slot_pipe`, the model of `blocked_test`); it waits by event, never for a time. The
//// dashboard is a development tool, so the client has no say: the evidence is POSIX `rename`
//// (atomic for a reader), the measurements on the step's issue (400 renames on the sitting
//// folder's own mount: no cut, short, mixed or missing read), and OTP's file calls, named in
//// each test.

import genesis_prime/platform/health/look.{type Look}
import genesis_prime/platform/health/look_file
import gleam/bit_array
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Pid}
import gleam/otp/system
import gleam/string
import simplifile
import support/already_there
import support/event_wait
import support/mailbox_support
import support/recording_support
import support/slot_pipe
import tools/owned_test

/// A look of no maps, told apart from another by its `seq`.
fn look_number(seq: Int) -> Look {
  look.assemble(
    seq:,
    generation: 1,
    began_ms: 0,
    ended_ms: seq,
    listing: Ok([]),
  )
}

/// The look the file holds: its text must be exactly one whole record.
fn look_at(path: String) -> Result(Look, Nil) {
  let assert Ok(text) = simplifile.read(path) as "the file reads"
  look.decode(text)
}

/// Source: the step's disposition 2 (the write goes to a temporary sibling and is renamed onto
/// the file) and its measurement M1 (a rename on the sitting folder's mount shows a reader no
/// cut, short, mixed or missing file).
pub fn a_write_leaves_one_whole_record_in_look_rec_and_no_temporary_sibling_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let file = folder <> "/look.rec"
    let first = look_number(1)
    assert look_file.write(file, look.encode(first)) == Ok(Nil)
      as "the write succeeds"
    assert look_at(file) == Ok(first) as "look.rec holds the whole record"
    assert simplifile.is_file(file <> ".tmp") == Ok(False)
      as "no temporary sibling is left"
    Nil
  })
}

/// Source: the step's Stop-if on folder growth; `sampler.gleam:161-164` (the sampler's write
/// truncates the file in place, which this write must not).
pub fn a_second_write_replaces_the_first_whole_and_the_folder_holds_only_the_file_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let file = folder <> "/look.rec"
    let third = look_number(3)
    assert look_file.write(file, look.encode(look_number(1))) == Ok(Nil)
    assert look_file.write(file, look.encode(look_number(2))) == Ok(Nil)
    assert look_at(file) == Ok(look_number(2))
      as "the second record replaces the first"
    assert look_file.write(file, look.encode(third)) == Ok(Nil)
    assert look_at(file) == Ok(third) as "look.rec holds the third record"
    assert simplifile.read_directory(folder) == Ok(["look.rec"])
      as "the folder holds look.rec and nothing else"
    Nil
  })
}

/// Source: measured on issue 1805 and modelled in `blocked_test.gleam`: a write-only open of a
/// named pipe waits for a reader, so the write cannot get past the open of the sibling until
/// the test opens one; Codex finding 4 of the step's issue (a reader must never see the cut
/// file). The rename moves the pipe itself onto `look.rec`, so the new record is read from
/// the pipe, and the pipe is removed from `look.rec` after.
pub fn a_write_that_cannot_finish_leaves_the_last_whole_record_in_look_rec_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let file = folder <> "/look.rec"
    let first = look_number(1)
    let second = look_number(2)
    assert look_file.write(file, look.encode(first)) == Ok(Nil)
      as "the first write succeeds"

    let pipe = slot_pipe.swap(file: file <> ".tmp")
    let done = process.new_subject()
    let writer =
      process.spawn(fn() {
        process.send(done, look_file.write(file, look.encode(second)))
      })
    slot_pipe.wait_until_inside_the_call(writer)
    assert look_at(file) == Ok(first)
      as "while the write waits in the open of the sibling, look.rec holds the last whole record"

    let assert Ok(text) = bit_array.to_string(slot_pipe.release(pipe))
      as "the pipe gave text"
    assert look.decode(text) == Ok(second)
      as "the blocked write, let go, wrote the whole new record"
    assert process.receive_forever(done) == Ok(Nil) as "the write then finished"
    assert simplifile.is_file(file <> ".tmp") == Ok(False)
      as "the rename took the sibling's name away"
    let assert Ok(Nil) = simplifile.delete(file)
      as "the pipe, now at look.rec, is removed"
    Nil
  })
}

/// Source: the sampler's `write` result (`sampler.gleam:162-164`: the file error is returned,
/// never raised); POSIX `open(2)` and `rename(2)` (EISDIR for a directory where a file is
/// written or renamed onto, ENOENT for a missing folder; measured on macOS with `file:write_file`
/// and `file:rename`).
pub fn a_write_that_fails_returns_the_error_and_leaves_the_last_whole_record_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let first = look_number(1)
    let second = look_number(2)

    // The folder is gone.
    assert look_file.write(folder <> "/gone/look.rec", look.encode(second))
      == Error(simplifile.Enoent)
      as "a write in a folder that is not there returns the error"

    // The sibling's path is a directory.
    let sibling_dir = folder <> "/sibling"
    let assert Ok(Nil) = simplifile.create_directory_all(sibling_dir)
    let sibling_file = sibling_dir <> "/look.rec"
    assert look_file.write(sibling_file, look.encode(first)) == Ok(Nil)
    let assert Ok(Nil) = simplifile.create_directory_all(sibling_file <> ".tmp")
    assert look_file.write(sibling_file, look.encode(second))
      == Error(simplifile.Eisdir)
      as "a write with a directory at the sibling's path returns the error"
    assert look_at(sibling_file) == Ok(first)
      as "the last whole record stays when the sibling is a directory"

    // The target's path is a directory.
    let target_dir = folder <> "/target"
    let assert Ok(Nil) = simplifile.create_directory_all(target_dir)
    let target_file = target_dir <> "/look.rec"
    let assert Ok(Nil) = simplifile.create_directory_all(target_file)
    assert look_file.write(target_file, look.encode(second))
      == Error(simplifile.Eisdir)
      as "a write with a directory at the target's path returns the error"
    assert simplifile.is_directory(target_file) == Ok(True)
      as "the directory at the target's path is unchanged"
    Nil
  })
}

/// Source: the fixed sibling name (the same name for every write, so a pipe can hold its open
/// and a write that was killed leaves a file the next write replaces); `simplifile.write`
/// truncates the file it opens, so junk longer than the record leaves no tail.
pub fn a_stale_sibling_from_a_killed_write_is_replaced_by_the_next_write_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let file = folder <> "/look.rec"
    let first = look_number(1)
    let assert Ok(Nil) =
      simplifile.write(
        file <> ".tmp",
        "\u{0}junk" <> string.repeat("x", 10_000),
      )
    assert look_file.write(file, look.encode(first)) == Ok(Nil)
      as "the write succeeds over a stale sibling"
    assert look_at(file) == Ok(first)
      as "look.rec holds the whole record, no junk"
    assert simplifile.read_directory(folder) == Ok(["look.rec"])
      as "the stale sibling is gone"
    Nil
  })
}

/// The process of a registered name. The caller names `file_server_2`, which every running
/// node has.
@external(erlang, "erlang", "whereis")
fn registered(name: Atom) -> Pid

/// Resumes `server` when `owner` ends, so a test that ends with the hold still on cannot leave
/// the node's file server suspended for the tests that run after it.
fn resume_when_owner_ends(server: Pid, owner: Pid) -> Nil {
  let _guardian =
    process.spawn_unlinked(fn() {
      let _down =
        process.new_selector()
        |> process.select_specific_monitor(process.monitor(owner), fn(down) {
          down
        })
        |> process.selector_receive_forever
      system.resume(server)
    })
  Nil
}

/// Source: measured on OTP 29.1.3 (issue 1805's "Failures of the write itself" and this step's
/// own measurement): with `file_server_2` suspended, a raw write and `prim_file:rename/2`
/// return, and `file:rename/2` and `file:read_file_info/1` wait for the server (`file.erl`
/// asks the server for a rename; `file_server.erl` answers it with `prim_file:rename`), so a
/// write that renamed through `file:` would hold the node's file server on a hung mount.
/// The test holds this node's file server only between the hold and the resume below, and
/// ends the hold at the first of two events: the write has ended, or its call waits in the
/// held server's mailbox. So no wait in it is open on the write, and a write that needs the
/// server fails at once instead of waiting. A guardian resumes the server if the test process
/// ends first. The control is a probe's file call, which must wait in the held server, so the
/// write cannot pass by the hold being no hold. The helpers run once before the hold, so no
/// module is loaded from disk while it lasts.
pub fn a_write_completes_while_the_nodes_file_server_is_held_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let file = folder <> "/look.rec"
    let second = look_number(2)
    assert look_file.write(file, look.encode(look_number(1))) == Ok(Nil)
      as "the first write succeeds before the hold, and loads what a write uses"
    event_wait.until("the helpers are loaded", fn() {
      process.is_alive(process.self())
      && !mailbox_support.call_waiting_from(
        pid: process.self(),
        caller: process.self(),
      )
    })
    already_there.nothing(
      on: process.new_subject(),
      because: "no one sends to a subject made here",
    )

    let server = registered(atom.create("file_server_2"))
    resume_when_owner_ends(server, process.self())
    system.suspend(server)

    let probe_done = process.new_subject()
    let probe =
      process.spawn_unlinked(fn() {
        process.send(probe_done, simplifile.is_file(folder))
      })
    event_wait.until("the probe's file call waits in the held server", fn() {
      mailbox_support.call_waiting_from(pid: server, caller: probe)
      || !process.is_alive(probe)
    })
    let probe_ended =
      already_there.look(
        from: probe_done,
        because: "the probe sends its result before it ends, and the wait saw it end",
      )

    let write_done = process.new_subject()
    let writer =
      process.spawn_unlinked(fn() {
        process.send(write_done, look_file.write(file, look.encode(second)))
      })
    event_wait.until(
      "the write ends or its call waits in the held server",
      fn() {
        !process.is_alive(writer)
        || mailbox_support.call_waiting_from(pid: server, caller: writer)
      },
    )
    let write_ended =
      already_there.look(
        from: write_done,
        because: "the write sends its result before it ends, and the wait saw it end",
      )
    system.resume(server)

    assert probe_ended == Error(Nil)
      as "the probe's file call waited for the held server, so the hold held"
    assert write_ended == Ok(Ok(Nil))
      as "the write finished while the file server was held"
    assert look_at(file) == Ok(second)
      as "look.rec holds the record the held-server write wrote"
    assert simplifile.read_directory(folder) == Ok(["look.rec"])
      as "the folder holds look.rec and nothing else"
    Nil
  })
}
