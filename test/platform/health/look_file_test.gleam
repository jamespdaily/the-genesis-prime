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
import gleam/erlang/process
import gleam/string
import simplifile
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
