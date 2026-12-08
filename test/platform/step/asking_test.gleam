//// The shared ask module on plain processes and its deadline as a table.
//// Expected values come from these places.
//// - The doc comments of `genesis_prime/platform/step/asking`: the wait takes only the
////   answers, the target's end and the exits, and ends at the node's deadline
////   whatever else arrives; the parent's exit ends it as `ParentStopping`, another
////   process's is skipped; the ask's deadline is the node's time for its input plus
////   the time the ask allows.
//// - The connection shell's contract for the same wait (`ask_test`).
//// Every wait is for an event, with a deadline a passing test never reaches, except
//// the tests about a deadline passing, which allow a few hundred milliseconds of the
//// node's own time.

import genesis_prime/platform/step/asking
import genesis_prime/platform/step/step.{type Now, Ask, AskId, Now}
import gleam/erlang/process
import gleam/erlang/reference
import gleam/list
import root/ask_support
import support/event_wait
import support/mailbox_support
import tools/open_wait
import tools/owned_test

/// A process that sends `target` 500 messages that no wait takes, as fast as it can.
fn flooding(target: process.Pid) -> process.Pid {
  process.spawn_unlinked(fn() { flood(target, 500) })
}

fn flood(target: process.Pid, left: Int) -> Nil {
  case left {
    0 -> Nil
    _ -> {
      mailbox_support.send_raw(to: target, message: Nil)
      flood(target, left - 1)
    }
  }
}

pub fn a_wait_ends_at_its_deadline_though_other_messages_keep_arriving_test() -> Nil {
  use <- owned_test.run(10_000)
  let answers = process.new_subject()
  let target = ask_support.idle_process()
  let parent = ask_support.idle_process()
  let flooder = flooding(process.self())
  let before = ask_support.monotonic_ms()
  let asking.Finished(waited:, ..) =
    asking.wait(
      answers:,
      tag: reference.new(),
      target: asking.Service(pid: target),
      parent:,
      kept: asking.no_kept(),
      deadline_ms: before + 200,
      stop_allowance_ms: 0,
    )
  let took = ask_support.monotonic_ms() - before
  process.kill(flooder)
  process.kill(target)
  process.kill(parent)
  let assert asking.DeadlinePassed = waited
    as "no answer came, and the stream of other messages did not put the end off"
  assert took >= 200 && took < 2000
    as "the wait ended within the time the ask allowed, though messages kept arriving"
}

/// What the waiter tells the test: the processes it linked, the subject its waits
/// are answered on, and the end of each of its two waits.
type Waiter {
  Linked(
    worker: process.Pid,
    parent: process.Pid,
    answers: process.Subject(#(reference.Reference, String)),
    tag: reference.Reference,
  )
  Ended(waited: String)
}

pub fn an_exit_of_a_process_that_is_not_the_parent_does_not_end_a_wait_test() -> Nil {
  use <- owned_test.run(10_000)
  let told = process.new_subject()
  // The waiter traps exits and links a worker that is not its parent and a process
  // it takes as its parent. Its first wait is answered after the worker has ended,
  // its second ends with the parent.
  let waiter =
    process.spawn_unlinked(fn() {
      process.trap_exits(True)
      let answers = process.new_subject()
      let worker =
        process.spawn(fn() { process.receive_forever(process.new_subject()) })
      let parent =
        process.spawn(fn() { process.receive_forever(process.new_subject()) })
      let target = ask_support.idle_process()
      let tag = reference.new()
      process.send(told, Linked(worker:, parent:, answers:, tag:))
      let asking.Finished(waited: first, ..) =
        asking.wait(
          answers:,
          tag:,
          target: asking.Service(pid: target),
          parent:,
          kept: asking.no_kept(),
          deadline_ms: ask_support.monotonic_ms() + 8000,
          stop_allowance_ms: 0,
        )
      process.send(told, Ended(waited: describe(first)))
      let asking.Finished(waited: second, ..) =
        asking.wait(
          answers:,
          tag: reference.new(),
          target: asking.Service(pid: target),
          parent:,
          kept: asking.no_kept(),
          deadline_ms: ask_support.monotonic_ms() + 8000,
          stop_allowance_ms: 0,
        )
      process.send(told, Ended(waited: describe(second)))
    })
  let waiter_ended = process.monitor(waiter)
  let from_waiter = fn(what) {
    let selector =
      process.new_selector()
      |> process.select_map(told, Ok)
      |> process.select_specific_monitor(waiter_ended, fn(_down) { Error(Nil) })
    let assert Ok(heard) = open_wait.selected(selector:, what:)
      as "the waiter ended before it told the test"
    heard
  }
  let assert Linked(worker:, parent:, answers:, tag:) =
    from_waiter("the waiter's linked processes")
    as "the waiter reports its processes first"
  // The worker, which is not the parent, ends; once it is gone the answer is sent.
  let ended = process.monitor(worker)
  process.kill(worker)
  let _reason = ask_support.ended(watched: ended, what: "the worker to end")
  // The worker's exit signal comes from another sender than the answer: the answer
  // is sent once the waiter has taken that signal, which removes its link.
  event_wait.until("the waiter took the worker's exit signal", fn() {
    !list.contains(mailbox_support.linked(waiter), worker)
  })
  process.send(answers, #(tag, "the answer"))
  assert from_waiter("the end of the first wait")
    == Ended(waited: "replied the answer")
    as "the worker's exit did not end the wait: the answer after it did"
  // The parent ends: the second wait is a stop.
  process.kill(parent)
  assert from_waiter("the end of the second wait")
    == Ended(waited: "the parent is stopping")
    as "the parent's exit ends a wait as a stop"
}

fn describe(waited: asking.Waited(String)) -> String {
  case waited {
    asking.Replied(answer:) -> "replied " <> answer
    asking.TargetEnded -> "the target ended"
    asking.ParentStopping -> "the parent is stopping"
    asking.DeadlinePassed -> "the deadline passed"
  }
}

/// A table of the ask's deadline on the node's clock: the node's time for the input
/// plus the time the ask allows from the input's own time.
type Row {
  Row(what: String, taken_ms: Int, at: Now, deadline_ms: Int, expected: Int)
}

pub fn an_asks_deadline_is_the_nodes_time_for_the_input_plus_the_time_the_ask_allows_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    Row(
      what: "both clocks equal: the ask's own deadline",
      taken_ms: 1000,
      at: Now(monotonic_ms: 1000, filetime: 0),
      deadline_ms: 2500,
      expected: 2500,
    ),
    Row(
      what: "the input's Now a recording's and the node's another: only the time allowed carries over",
      taken_ms: 50_000,
      at: Now(monotonic_ms: -1000, filetime: 0),
      deadline_ms: 0,
      expected: 51_000,
    ),
    Row(
      what: "a deadline already past: before the node's time for the input",
      taken_ms: 1000,
      at: Now(monotonic_ms: 1000, filetime: 0),
      deadline_ms: 900,
      expected: 900,
    ),
  ]
  list.each(rows, fn(row) {
    let ask = Ask(ask: AskId(1), request: Nil, deadline_ms: row.deadline_ms)
    assert asking.real_deadline_ms(taken_ms: row.taken_ms, at: row.at, ask:)
      == row.expected
      as row.what
  })
}
