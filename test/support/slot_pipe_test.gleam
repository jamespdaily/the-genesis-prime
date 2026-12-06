//// The readers of the slot pipe (`support/slot_pipe`) on a real named pipe, with plain Erlang
//// processes as writers, ordered by messages. The rules they check are the pipe's own: a
//// read-only open waits until a writer opens (`fifo(7)`), and a read gives end of file when no
//// writer has the pipe open and none of its bytes are left (`pipe(7)`).

import gleam/erlang/process.{type Subject}
import support/late_write
import support/recording_support
import support/slot_pipe
import tools/open_wait
import tools/owned_test

/// A writer that opens `file` write-only, which waits for a reader, closes it without a byte,
/// and says so on `closed`.
fn spawn_writer_that_writes_nothing(file: String, closed: Subject(Nil)) -> Nil {
  let _writer =
    process.spawn(fn() {
      late_write.close(late_write.open(file))
      process.send(closed, Nil)
    })
  Nil
}

/// A writer that opens `file` write-only, writes `bytes`, closes it, and says so on `closed`.
fn spawn_writer_of(file: String, bytes: BitArray, closed: Subject(Nil)) -> Nil {
  let _writer =
    process.spawn(fn() {
      let handle = late_write.open(file)
      late_write.write(handle, bytes)
      late_write.close(handle)
      process.send(closed, Nil)
    })
  Nil
}

/// Source: the pipe's rule (`pipe(7)`: a read sees end of file once every writer has closed).
/// The old order opens the reader when the earlier writer has come and reads at once, so the
/// read ends empty before the later writer opens; its record, written after, is still in the
/// pipe for the next read. The new order holds the reader open across the earlier writer's
/// close, so the later writer's bytes are there for `drain`.
pub fn a_pipe_read_by_a_reader_opened_first_gives_the_later_writers_bytes_after_an_earlier_writer_closed_empty_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let record = <<"the later writer's one whole record\n":utf8>>
    let closed = process.new_subject()

    let old_file = folder <> "/old.pipe"
    let old = slot_pipe.swap(file: old_file)
    spawn_writer_that_writes_nothing(old_file, closed)
    assert slot_pipe.release(old) == <<>>
      as "the old order: a read begun when the earlier writer had come ends empty when it goes"
    open_wait.received(closed, "the earlier writer's close, old order")
    spawn_writer_of(old_file, record, closed)
    assert slot_pipe.release(old) == record
      as "the later writer's record was still to come when the old order's read ended"
    open_wait.received(closed, "the later writer's close, old order")

    let new_file = folder <> "/new.pipe"
    let new = slot_pipe.swap(file: new_file)
    spawn_writer_that_writes_nothing(new_file, closed)
    let reader = slot_pipe.open_reader(new)
    open_wait.received(closed, "the earlier writer's close, new order")
    spawn_writer_of(new_file, record, closed)
    open_wait.received(closed, "the later writer's close, new order")
    assert slot_pipe.drain(reader) == record
      as "the reader opened first gives the later writer's whole record"
  })
}

/// Source: `fifo(7)` (a read-only open returns once a writer has the pipe open) and `pipe(7)`. A
/// reader that waits for no writer ends at end of file when no writer comes, and a writer
/// blocked in its open, which a killed call can be, is let go and closes without a byte.
pub fn a_reader_that_waits_for_no_writer_gives_eof_when_none_comes_and_lets_a_blocked_writer_go_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let file = folder <> "/none.pipe"
    let pipe = slot_pipe.swap(file:)
    assert slot_pipe.drain(slot_pipe.open_reader_that_waits_for_no_writer(pipe))
      == <<>>
      as "no writer comes, so the pipe gives end of file"

    let closed = process.new_subject()
    spawn_writer_that_writes_nothing(file, closed)
    let reader = slot_pipe.open_reader_that_waits_for_no_writer(pipe)
    open_wait.received(closed, "the blocked writer's close")
    assert slot_pipe.drain(reader) == <<>>
      as "the writer that was let go wrote nothing"
  })
}
