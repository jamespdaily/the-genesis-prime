//// The sampler's truncating write when it cannot finish: the health file is swapped for a named
//// pipe, and a write-only open of a pipe waits for a reader, so the sampler's call cannot return
//// until the test opens a reader (`slot_pipe`). The tests wait by event, never for a time. The
//// dashboard is a development tool, so the client has no say: the evidence is OTP's file and
//// supervisor behaviour and the measurements on issue 1805 (comment "Design"), named in each
//// test.

import genesis_prime/platform/health/health.{Tick}
import genesis_prime/platform/health/report
import genesis_prime/platform/health/status
import genesis_prime/platform/health/tree
import gleam/bit_array
import gleam/dict
import gleam/erlang/atom
import gleam/erlang/process
import gleam/option.{Some}
import gleam/otp/actor
import gleam/otp/static_supervisor as supervisor
import gleam/string
import root/ask_support
import simplifile
import support/event_wait
import support/factory_support
import support/health_support
import support/mailbox_support
import support/recording_support
import support/slot_pipe
import tools/open_wait
import tools/owned_test

/// The text a released pipe gave, as the one whole record it must be.
fn record_of(bytes: BitArray) -> report.Report {
  let assert Ok(text) = bit_array.to_string(bytes)
    as "the pipe's bytes are text"
  let assert Ok(_json) = report.unframe(text)
    as {
      "the pipe holds exactly one whole record, and gave "
      <> string.inspect(bytes)
    }
  let assert Some(found) = report.latest(text)
    as "latest returns the record the pipe held"
  found
}

/// Source: measured on issue 1805 (the design's "Failures of the write itself": with one raw
/// writer blocked all five probes returned, with the file server held three of them blocked; a
/// raw write runs in the caller on a dirty IO thread).
pub fn a_sampler_blocked_in_the_truncating_open_holds_neither_the_file_server_nor_other_raw_writes_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:)
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(_status, sampler) = health_support.start(rig)
    let _first = health_support.whole_record(rig, seq: 1, generation: 1)
    assert simplifile.is_file(rig.file) == Ok(True)
      as "tick 1 wrote a regular file"

    let pipe = slot_pipe.swap(file: rig.file)
    health_support.feed(rig, health_support.reading(active: 20, total: 200))
    process.send(sampler, Tick)
    slot_pipe.wait_until_inside_the_call(health_support.pid_of(sampler))

    assert simplifile.is_file(folder <> "/elsewhere.txt") == Ok(False)
      as "the file server answers while the sampler is blocked"
    assert simplifile.is_file(rig.file) == Ok(False)
      as "the file server answers about the pipe itself"
    assert simplifile.write(folder <> "/other.txt", "x") == Ok(Nil)
      as "another raw write finishes while the sampler is blocked"
    assert simplifile.read(folder <> "/other.txt") == Ok("x")

    let released = record_of(slot_pipe.release(pipe))
    assert released.seq == 2 as "the pipe holds the record of tick 2"
    let sampler = health_support.await_tick(rig)
    slot_pipe.remove(pipe)
    let _sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 30, total: 300),
      )
    let _next = health_support.whole_record(rig, seq: 3, generation: 1)
    assert simplifile.is_file(rig.file) == Ok(True)
      as "the next tick writes a regular file again"
    Nil
  })
}

/// Source: measured on issue 1805 (a killed process ends, its thread stays until the OS returns
/// it; an append writer blocked in `open_nif`, killed, released, gave `eof`; a write blocked on a
/// full pipe landed the whole record after the drain); the design's "Failures of the write
/// itself" and its open question 6 (no guard against the second blocked call).
pub fn a_blocked_write_ended_by_an_outside_kill_leaves_the_replacement_blocked_the_same_way_and_the_pipe_holding_one_whole_record_and_nothing_from_the_killed_call_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:)
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(status, sampler) = health_support.start(rig)
    let _first = health_support.whole_record(rig, seq: 1, generation: 1)

    let pipe = slot_pipe.swap(file: rig.file)
    health_support.feed(rig, health_support.reading(active: 20, total: 200))
    process.send(sampler, Tick)
    let killed = health_support.pid_of(sampler)
    slot_pipe.wait_until_inside_the_call(killed)

    // The replacement's first tick takes the reading put before the kill.
    health_support.feed(rig, health_support.reading(active: 30, total: 300))
    process.kill(killed)
    let replacement = health_support.replacement_of(status, killed)
    slot_pipe.wait_until_inside_the_call(replacement)

    let reader = slot_pipe.open_reader(pipe)
    let sampler = health_support.await_tick(rig)
    slot_pipe.remove(pipe)
    let released = record_of(slot_pipe.drain(reader))
    assert released.seq == 3 && released.generation == 2
      as "the pipe holds the replacement's record whole and nothing from the killed call"
    let _sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 40, total: 400),
      )
    let _next = health_support.whole_record(rig, seq: 4, generation: 2)
    assert simplifile.is_file(rig.file) == Ok(True)
      as "the next tick writes a regular file again"
    Nil
  })
}

/// Source: OTP `supervisor.erl` (a supervisor that ends sends each child `exit(Pid, shutdown)`
/// and waits for its shutdown time before it kills); measured on issue 1805 (a process blocked in
/// a raw write ended within 300 ms of `exit(shutdown)`). The shutdown time passed through the
/// settings is 60,000 ms, so no race with the production 1000 ms is possible. The wait has no
/// limit of its own, so an exit the sampler ignores shows as the test's deadline, never as a
/// pass. No clock is read.
pub fn stopping_the_status_supervisor_while_the_sampler_is_blocked_in_a_write_ends_it_with_the_reason_shutdown_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:)
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    // The supervisor's parent is a process of its own, so the test can end it.
    let started = process.new_subject()
    let parent =
      process.spawn_unlinked(fn() {
        let assert Ok(actor.Started(pid: status, ..)) =
          status.start(rig.settings)
          as "the status supervisor starts"
        process.send(started, status)
        open_wait.received(process.new_subject(), "the end of the test")
      })
    let _status = open_wait.received(started, "the status supervisor's start")
    let sampler = health_support.await_tick(rig)
    // The monitor is in place while the sampler is idle, before anything is sent that ends it.
    let blocked = health_support.pid_of(sampler)
    let monitor = mailbox_support.monitor_in_place(blocked)
    let _first = health_support.whole_record(rig, seq: 1, generation: 1)

    let pipe = slot_pipe.swap(file: rig.file)
    health_support.feed(rig, health_support.reading(active: 20, total: 200))
    process.send(sampler, Tick)
    slot_pipe.wait_until_inside_the_call(blocked)

    process.kill(parent)
    let assert process.ProcessDown(reason:, ..) =
      process.new_selector()
      |> process.select_specific_monitor(monitor, fn(down) { down })
      |> open_wait.selected("the sampler's end")
    assert reason == process.Abnormal(atom.to_dynamic(atom.create("shutdown")))
      as "the sampler's exit reason is shutdown"

    let reader = slot_pipe.open_reader_that_waits_for_no_writer(pipe)
    slot_pipe.remove(pipe)
    assert slot_pipe.drain(reader) == <<>>
      as "the killed call wrote nothing, so the pipe gives eof"
  })

  // The row of the count call: the sampler is blocked in a call to a supervisor that is
  // suspended, which stays in its mailbox (`mailbox_support.call_waiting_from`), and the same
  // exit ends it. The bound is 60,000 ms, so the call is still waiting when the exit comes.
  recording_support.in_folder(fn(folder) {
    let creatures = factory_support.new_name("creatures_of_the_stop_row")
    let _factories =
      factory_support.start(
        supervisor.OneForOne,
        intensity: 3,
        period: 10,
        names: [creatures],
      )
    let rig =
      health_support.rig(folder:)
      |> health_support.watching(
        [health.watch(tree.Creatures, creatures)],
        bound_ms: 60_000,
      )
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let started = process.new_subject()
    let parent =
      process.spawn_unlinked(fn() {
        let assert Ok(actor.Started(pid: status, ..)) =
          status.start(rig.settings)
          as "the status supervisor starts"
        process.send(started, status)
        open_wait.received(process.new_subject(), "the end of the test")
      })
    let _status = open_wait.received(started, "the status supervisor's start")
    let sampler = health_support.await_tick(rig)
    let blocked = health_support.pid_of(sampler)
    let monitor = mailbox_support.monitor_in_place(blocked)
    assert health_support.tree_of(rig)
      == Some(
        dict.from_list([
          #(tree.Creatures, Some(tree.Counted(active: 0, restarts: 0))),
        ]),
      )
      as "control: the sampler counts the supervisor while it answers"

    let supervisor_pid = factory_support.pid_of(creatures)
    ask_support.while_suspended(process: supervisor_pid, body: fn() {
      health_support.feed(rig, health_support.reading(active: 20, total: 200))
      process.send(sampler, Tick)
      event_wait.until(
        "the sampler's count call waits in the suspended supervisor's mailbox",
        fn() { mailbox_support.call_waiting_from(supervisor_pid, blocked) },
      )

      process.kill(parent)
      let assert process.ProcessDown(reason:, ..) =
        process.new_selector()
        |> process.select_specific_monitor(monitor, fn(down) { down })
        |> open_wait.selected("the sampler's end")
      assert reason
        == process.Abnormal(atom.to_dynamic(atom.create("shutdown")))
        as "the sampler's exit reason is shutdown while it is blocked in a count call"
    })
  })
}
