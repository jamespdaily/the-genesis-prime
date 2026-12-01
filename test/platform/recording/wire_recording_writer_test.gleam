//// The one writer of a recorded connection's file (genesis_prime/platform/recording/writer). Expected
//// values come from the writer's doc comment and the file's layout (`genesis_prime/platform/recording/wire_recording`):
//// the sequence numbers of a file grow from line to line, whichever shell of the player took the
//// line, and each call answers the sequence of the line it appended; the writer ends with the
//// connection that owns it, after the commands already in its mailbox; a call to a writer that has
//// ended fails and ends no shell; a writer that cannot write fails every later call and ends no
//// shell. Every wait is for an event the test's own condition ends.

import genesis_prime/platform/recording/recorder.{type WireWriter}
import genesis_prime/platform/recording/wire_recording.{
  type Line, Client, Closing, Took, Wrote,
}
import genesis_prime/platform/recording/writer.{type Writer}
import genesis_prime/platform/step/step.{type Now, Now}
import gleam/erlang/process.{type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/otp/system
import simplifile
import support/event_wait
import support/mailbox_support
import support/recording_support
import support/supervisor_children
import tools/log_capture
import tools/open_wait
import tools/owned_test

fn at(ms: Int) -> Now {
  Now(monotonic_ms: ms, filetime: ms * 10)
}

/// A recording opened in `folder` with its header written, as the link's shell opens it, and
/// the path of its file.
fn opened(folder folder: String) -> #(WireWriter, String) {
  let assert Ok(Some(wire)) =
    recorder.open_if(
      recorder: Some(recording_support.wire_recorder(folder:)),
      rule_name: "game_rule",
      connection: 1,
      accept_ordinal: 1,
      seed: recording_support.counting_seed(),
    )
    as "the recording opens"
  let assert Ok([name]) = simplifile.read_directory(folder)
    as "one recording in the folder"
  #(wire, folder <> "/" <> name)
}

/// A writer supervisor under a supervisor of the test's own, and its name.
fn started_supervisor() -> process.Name(writer.WriterSupervisor) {
  let name = process.new_name("writers")
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.restart_tolerance(intensity: 3, period: 10)
    |> supervisor.add(writer.supervisor(name:, shutdown_ms: 1000))
    |> supervisor.start
    as "the writer supervisor started"
  process.unlink(started.pid)
  name
}

/// A process that starts the writer of `wire` as the link's shell does, hands it to the test and
/// waits to be told to end. It is the writer's owner.
fn an_owner(
  supervisor supervisor: process.Name(writer.WriterSupervisor),
  wire wire: WireWriter,
) -> #(Pid, Writer, Subject(Nil)) {
  let started = process.new_subject()
  let end = process.new_subject()
  let owner =
    process.spawn_unlinked(fn() {
      process.send(
        started,
        writer.start(supervisor:, wire:, answer_ms: 600_000, failed: fn(_error) {
          Nil
        }),
      )
      process.receive_forever(end)
    })
  let assert Ok(writer) =
    open_wait.received(from: started, what: "the writer to start")
    as "the writer starts"
  #(owner, writer, end)
}

fn writer_pid(writer writer: Writer) -> Pid {
  let assert Ok(pid) = writer.process(writer:) as "the writer is a process"
  pid
}

fn read_back(path path: String) -> wire_recording.Recording {
  let assert Ok(text) = simplifile.read(path) as "the file reads"
  let assert Ok(recording) = wire_recording.read(text)
    as "the file is a recording whose sequence numbers grow"
  recording
}

/// The numbers 1 to 50, one for each line a shell takes.
fn fifty() -> List(Int) {
  list.index_map(list.repeat(Nil, 50), fn(_, index) { index + 1 })
}

fn sequence_of(line line: Line) -> Int {
  case line {
    Took(sequence:, ..) | wire_recording.TookBy(sequence:, ..) -> sequence
    Wrote(sequence:, ..) -> sequence
  }
}

pub fn lines_of_two_shells_of_one_player_reach_the_file_in_sequence_order_through_one_writer_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let supervisor = started_supervisor()
  let #(wire, path) = opened(folder:)
  let #(_owner, link, _end) = an_owner(supervisor:, wire:)
  // The unit's shell takes inputs while the link's shell writes: each call answers the sequence
  // of its own line.
  let unit_lines = process.new_subject()
  let _unit =
    process.spawn_unlinked(fn() {
      process.send(
        unit_lines,
        list.map(fifty(), fn(n) {
          let assert Ok(sequence) =
            writer.taken(link, at: at(n), input: wire_recording.Woken)
            as "the unit's line is written"
          sequence
        }),
      )
    })
  let link_lines =
    list.map(fifty(), fn(n) {
      let assert Ok(sequence) = writer.sent(link, bytes: <<n>>)
        as "the link's line is written"
      sequence
    })
  let unit_lines =
    open_wait.received(from: unit_lines, what: "the unit's lines")
  let assert Ok(closing) = writer.closed(link, by: Client)
    as "the closing line is written"
  let recording = read_back(path:)
  let sequences = list.map(recording.lines, sequence_of)
  assert list.length(sequences) == 100
  assert sequences == list.sort(sequences, int.compare)
    as "the sequence numbers grow down the file, whichever shell took the line"
  assert list.sort(list.append(unit_lines, link_lines), int.compare)
    == sequences
    as "each call answered the sequence of the line it appended"
  assert recording.closing == Some(Closing(sequence: closing, by: Client))
  assert list.all(sequences, fn(sequence) { sequence < closing })
    as "the closing line comes after every line"
}

pub fn a_recorder_that_fails_ends_the_recording_and_no_shell_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let supervisor = started_supervisor()
  let #(wire, path) = opened(folder:)
  let #(owner, link, _end) = an_owner(supervisor:, wire:)
  let lines = process.new_subject()
  let capture = log_capture.start(from: writer_pid(writer: link), into: lines)
  // The folder goes away: the next line cannot be written.
  let assert Ok(Nil) = simplifile.delete(folder) as "the folder is removed"
  let assert Error(writer.Failed(first)) = writer.sent(link, bytes: <<1>>)
    as "a line that cannot be written fails its call"
  assert first.path == path
  let #(level, text) =
    open_wait.received(from: lines, what: "the log line of the failure")
  assert level == "error"
  assert text != ""
  // The folder is back, and the recording is over: no line is written, and the call fails again.
  let assert Ok(Nil) = simplifile.create_directory_all(folder)
    as "the folder is made again"
  assert writer.taken(link, at: at(1), input: wire_recording.Woken)
    == Error(writer.Failed(first))
    as "every later call answers the first failure"
  assert simplifile.read_directory(folder) == Ok([])
    as "nothing was written after the failure"
  assert mailbox_support.drain(lines) == [] as "the failure was logged once"
  log_capture.stop(capture)
  assert process.is_alive(owner) as "no shell ended with the recording"
  assert process.is_alive(writer_pid(writer: link))
    as "the writer stays to answer, so no shell is linked to its end"
}

pub fn a_writer_ends_with_the_connection_that_owns_it_and_leaves_none_behind_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let supervisor = started_supervisor()
  let #(wire, _path) = opened(folder:)
  let #(owner, link, _end) = an_owner(supervisor:, wire:)
  let pid = writer_pid(writer: link)
  let assert Ok(supervisor_pid) = process.named(supervisor)
    as "the writer supervisor runs"
  assert supervisor_children.in_start_order(supervisor_pid) == [pid]
    as "the writer is the supervisor's child"
  let monitor = process.monitor(pid)
  process.kill(owner)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  event_wait.until("the supervisor holds no writer", fn() {
    supervisor_children.in_start_order(supervisor_pid) == []
  })
}

pub fn a_unit_line_that_reaches_the_writer_after_its_owner_died_fails_the_call_and_ends_no_shell_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let supervisor = started_supervisor()
  let #(wire, path) = opened(folder:)
  let #(owner, link, _end) = an_owner(supervisor:, wire:)
  let pid = writer_pid(writer: link)
  let monitor = process.monitor(pid)
  process.kill(owner)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  let answers = process.new_subject()
  let unit =
    process.spawn_unlinked(fn() {
      process.send(
        answers,
        writer.taken(link, at: at(1), input: wire_recording.Woken),
      )
      process.sleep_forever()
    })
  let assert Error(writer.Failed(error)) =
    open_wait.received(from: answers, what: "the call's answer")
    as "the call to a writer that has ended fails"
  assert error.path == path
  assert process.is_alive(unit) as "the unit's shell goes on"
  assert read_back_so_far(path:).lines == [] as "nothing was written"
}

pub fn a_unit_line_sent_before_its_owner_died_is_written_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let supervisor = started_supervisor()
  let #(wire, path) = opened(folder:)
  let #(owner, link, _end) = an_owner(supervisor:, wire:)
  let pid = writer_pid(writer: link)
  let monitor = process.monitor(pid)
  // The writer is held while the unit's line is sent and the owner dies, so the line is in its
  // mailbox before the owner's end is.
  system.suspend(pid)
  let answers = process.new_subject()
  let _unit =
    process.spawn_unlinked(fn() {
      process.send(
        answers,
        writer.taken(link, at: at(1), input: wire_recording.Woken),
      )
    })
  event_wait.until("the unit's line waits for the writer", fn() {
    mailbox_support.queued(pid) == 1
  })
  process.kill(owner)
  event_wait.until("the owner's end waits for the writer too", fn() {
    mailbox_support.queued(pid) == 2
  })
  system.resume(pid)
  let assert Ok(sequence) =
    open_wait.received(from: answers, what: "the call's answer")
    as "the line sent before the owner died is written"
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  let recording = read_back_so_far(path:)
  assert list.map(recording.lines, sequence_of) == [sequence]
    as "the file holds the line"
  assert recording.closing == None
    as "a connection that crashed leaves no closing line"
}

fn read_back_so_far(path path: String) -> wire_recording.Recording {
  let assert Ok(text) = simplifile.read(path) as "the file reads"
  let assert Ok(recording) = wire_recording.read_so_far(text)
    as "the file reads as far as it goes"
  recording
}

pub fn a_recorder_that_dies_ends_the_recording_and_no_shell_test() -> Nil {
  use <- owned_test.run(30_000)
  // Row 14 of the failure table: the writer's own process ends (killed, not by its owner). Its
  // owner, the link's shell, is not linked to it and goes on; every later call of a shell of the
  // player fails with the writer's end and writes nothing; the supervisor, which starts the
  // writer as a temporary child, starts no other.
  use folder <- recording_support.in_folder
  let supervisor = started_supervisor()
  let #(wire, path) = opened(folder:)
  let #(owner, link, _end) = an_owner(supervisor:, wire:)
  let assert Ok(first) =
    writer.taken(link, at: at(1), input: wire_recording.Woken)
    as "a line is written while the writer lives"
  let pid = writer_pid(writer: link)
  let monitor = process.monitor(pid)
  process.kill(pid)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  let assert Error(writer.Failed(error)) =
    writer.taken(link, at: at(2), input: wire_recording.Woken)
    as "a call to the writer that died fails"
  assert error.path == path
  let assert Ok(supervisor_pid) = process.named(supervisor)
    as "the writer supervisor runs"
  event_wait.until("the supervisor holds no writer", fn() {
    supervisor_children.in_start_order(supervisor_pid) == []
  })
  assert process.is_alive(owner) as "no shell ended with the recording"
  assert list.map(read_back_so_far(path:).lines, sequence_of) == [first]
    as "the file holds the line written before the end and none after"
}

pub fn a_call_to_a_writer_that_is_alive_and_answers_nothing_fails_when_its_wait_ends_test() -> Nil {
  use <- owned_test.run(30_000)
  // The writer is held (stuck, as on a disk write): a call waits for its answer only as long as
  // the writer's `answer_ms` and then fails, so a shell is never blocked on it for ever. A wait
  // of 0 ms is over when no answer is in the mailbox, which the held writer guarantees.
  use folder <- recording_support.in_folder
  let supervisor = started_supervisor()
  let #(wire, path) = opened(folder:)
  let started = process.new_subject()
  let assert Ok(impatient) =
    writer.start(supervisor:, wire:, answer_ms: 0, failed: fn(_error) { Nil })
    as "the writer starts"
  process.send(started, impatient)
  let pid = writer_pid(writer: impatient)
  system.suspend(pid)
  let assert Error(writer.Failed(error)) = writer.sent(impatient, bytes: <<1>>)
    as "a call to a writer that gives no answer fails"
  assert error.path == path
  assert error.reason == "the writer gave no answer in time"
  system.resume(pid)
  assert process.is_alive(pid) as "the writer itself goes on"
}

pub fn a_closed_recording_and_a_failed_one_are_told_apart_and_a_failed_one_gets_no_closing_line_test() -> Nil {
  use <- owned_test.run(30_000)
  // A recording its connection closed answers `Closed` to a shell's later call: the line is
  // dropped and is no fault. A recording that failed answers `Failed` to every call, the call
  // to close included, and its file never gets a closing line.
  use closed_folder <- recording_support.in_folder
  let supervisor = started_supervisor()
  let #(closed_wire, closed_path) = opened(folder: closed_folder)
  let #(_owner, closed, _end) = an_owner(supervisor:, wire: closed_wire)
  let assert Ok(_closing) = writer.closed(closed, by: Client)
    as "the connection closes its recording"
  assert writer.taken_by(
      closed,
      shell: "unit",
      at: at(1),
      input: wire_recording.Woken,
    )
    == Error(writer.Closed)
    as "a unit's line after the close is told the recording is closed"
  assert writer.sent(closed, bytes: <<1>>) == Error(writer.Closed)
  assert writer.closed(closed, by: Client) == Error(writer.Closed)
    as "a recording closes once"
  assert read_back(path: closed_path).lines == []
    as "nothing was written after the closing line"
  use failed_folder <- recording_support.in_folder
  let #(failed_wire, failed_path) = opened(folder: failed_folder)
  let #(_owner, failed, _end) = an_owner(supervisor:, wire: failed_wire)
  let assert Ok(Nil) = simplifile.delete(failed_folder)
    as "the folder is removed"
  let assert Error(writer.Failed(first)) = writer.sent(failed, bytes: <<1>>)
    as "a line the file refuses is a failure"
  assert first.path == failed_path
  let assert Ok(Nil) = simplifile.create_directory_all(failed_folder)
    as "the folder is made again"
  assert writer.closed(failed, by: Client) == Error(writer.Failed(first))
    as "a failed recording is closed with the failure, not with a closing line"
  assert writer.taken_by(
      failed,
      shell: "unit",
      at: at(2),
      input: wire_recording.Woken,
    )
    == Error(writer.Failed(first))
    as "and a unit's later line is told it failed, not that it closed"
  assert simplifile.read_directory(failed_folder) == Ok([])
    as "no closing line, and nothing else, was written to the failed recording"
}
