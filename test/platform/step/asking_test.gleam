//// The shared ask module on plain processes and its deadline as a table.
//// Expected values come from these places.
//// - The doc comments of `genesis_prime/platform/step/asking`: the wait takes only the
////   answers, the target's end and the exits, and ends at the node's deadline
////   whatever else arrives; the parent's exit ends it as `ParentStopping`, another
////   process's is skipped; the ask's deadline is the node's time for its input plus
////   the time the ask allows.
////   A wait on a worker goes on after the parent's first exit, for the allowance, to the
////   answer, the worker's end or the bound (the first exit taken plus the allowance, or
////   the ask's deadline when that is sooner); a second exit or another process's changes
////   nothing; a wait on a service, or with no allowance, ends at the exit.
//// - The connection shell's contract for the same wait (`ask_test`).
//// Every wait is for an event, with a deadline a passing test never reaches, except
//// the tests about a deadline or a bound passing, which wait the node's own time (the
//// time a bound counts), with the margin each states where it sets it.

import genesis_prime/platform/step/asking
import genesis_prime/platform/step/deadline
import genesis_prime/platform/step/step.{type Now, Ask, AskId, Now}
import gleam/erlang/atom
import gleam/erlang/process
import gleam/erlang/reference
import gleam/list
import gleam/option.{type Option, None, Some}
import root/ask_support
import support/already_there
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
      deadline: deadline.ending_at(ends_at_ms: before + 200),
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
          deadline: deadline.ending_at(
            ends_at_ms: ask_support.monotonic_ms() + 8000,
          ),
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
          deadline: deadline.ending_at(
            ends_at_ms: ask_support.monotonic_ms() + 8000,
          ),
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
    assert asking.real_deadline(taken_ms: row.taken_ms, at: row.at, ask:)
      == deadline.ending_at(ends_at_ms: row.expected)
      as row.what
  })
}

/// One wait a waiter makes, in order: the ask's tag, the process it went to, the time
/// the ask allows from the moment the wait begins and the wait's `stop_allowance_ms`.
type Wait {
  Wait(
    tag: reference.Reference,
    target: asking.Target,
    allows_ms: Int,
    allowance_ms: Int,
  )
}

/// How a wait ended as the waiter tells it: the end, the stop it noted, whether this
/// ask's tag and any other ask's are kept after it, the node's time at its end, and whether
/// the process it waited for was alive then. The waiter looks at that itself: the signal
/// that ends a worker is one it sent, and a process is dead to the sender of an exit
/// signal once the signal is delivered.
type Report {
  Report(
    waited: String,
    stop: Option(Int),
    kept_this: Bool,
    kept_others: Bool,
    ended_ms: Int,
    target_alive: Bool,
  )
}

/// What the waiter tells the test: the subjects the test sends to once it is up, the end
/// of each wait in order, and whether the parent's exit was in its mailbox when asked.
type Told {
  Up(
    answers: process.Subject(#(reference.Reference, String)),
    go: process.Subject(Nil),
  )
  Reported(report: Report)
  Probed(exit_left: Bool)
}

/// A process that traps exits, takes the test as its parent and, once released, makes
/// its waits one after the other on its answers subject, each reported to the test.
/// A second release makes it say whether the parent's exit is still in its mailbox.
type Asker {
  Asker(
    pid: process.Pid,
    answers: process.Subject(#(reference.Reference, String)),
    go: process.Subject(Nil),
    told: process.Subject(Told),
  )
}

fn start_waiter(waits: List(Wait)) -> Asker {
  let told = process.new_subject()
  let parent = process.self()
  let pid =
    process.spawn_unlinked(fn() {
      process.trap_exits(True)
      let answers = process.new_subject()
      let go = process.new_subject()
      process.send(told, Up(answers:, go:))
      process.receive_forever(go)
      wait_each(waits, answers:, parent:, kept: asking.no_kept(), told:)
      process.receive_forever(go)
      process.send(told, Probed(exit_left: exit_waiting(parent)))
    })
  let assert Up(answers:, go:) =
    open_wait.received(from: told, what: "the waiter to be up")
    as "the waiter tells its subjects first"
  Asker(pid:, answers:, go:, told:)
}

fn wait_each(
  waits: List(Wait),
  answers answers: process.Subject(#(reference.Reference, String)),
  parent parent: process.Pid,
  kept kept: asking.Kept,
  told told: process.Subject(Told),
) -> Nil {
  case waits {
    [] -> Nil
    [wait, ..rest] -> {
      let asking.Finished(waited:, kept:, stop:) =
        asking.wait(
          answers:,
          tag: wait.tag,
          target: wait.target,
          parent:,
          kept:,
          deadline: deadline.ending_at(
            ends_at_ms: ask_support.monotonic_ms() + wait.allows_ms,
          ),
          stop_allowance_ms: wait.allowance_ms,
        )
      let ended_ms = ask_support.monotonic_ms()
      let target_alive =
        process.is_alive(case wait.target {
          asking.Worker(pid:) | asking.Service(pid:) -> pid
        })
      let without_this = asking.drop_late(kept:, tag: wait.tag)
      process.send(
        told,
        Reported(Report(
          waited: describe(waited),
          stop:,
          kept_this: without_this != kept,
          kept_others: without_this != asking.no_kept(),
          ended_ms:,
          target_alive:,
        )),
      )
      wait_each(rest, answers:, parent:, kept:, told:)
    }
  }
}

/// Whether the parent's exit is in the mailbox, taken as the shell takes any exit.
fn exit_waiting(parent: process.Pid) -> Bool {
  already_there.look_selected(
    from: process.new_selector()
      |> process.select_trapped_exits(fn(exit) { exit.pid == parent }),
    because: "the parent sent the exit before the release the waiter took, and two processes' signals keep their order",
  )
  == Ok(True)
}

fn release(waiter: Asker) -> Nil {
  process.send(waiter.go, Nil)
}

fn report_of(waiter: Asker) -> Report {
  let assert Reported(report) =
    open_wait.received(from: waiter.told, what: "the waiter's report of a wait")
    as "the waiter reports each wait once, and nothing else before its probe"
  report
}

/// Whether the parent's exit is left in the waiter's mailbox after its waits.
fn exit_left(waiter: Asker) -> Bool {
  release(waiter)
  let assert Probed(exit_left:) =
    open_wait.received(
      from: waiter.told,
      what: "the waiter's look at its mailbox",
    )
    as "the waiter reports no wait after the last"
  exit_left
}

fn answer(waiter: Asker, tag: reference.Reference) -> Nil {
  process.send(waiter.answers, #(tag, "the answer"))
}

/// Sends the waiter the exit the server's stop sends its connections. The exit's sender is
/// the calling process: the test, which is the waiter's parent.
fn stop_exit(waiter: Asker) -> Nil {
  process.send_abnormal_exit(waiter.pid, atom.create("shutdown"))
}

/// Sends the waiter the stop's exit and returns once the waiter has taken it from its mailbox:
/// the wait that takes the exit notes its stop at once, and the waiter takes nothing else
/// while it waits, so an empty mailbox shows it taken. The test's own exit signal and its read
/// of the mailbox are ordered, so the read never finds the mailbox empty before the exit is in
/// it.
fn stop_exit_taken(waiter: Asker) -> Nil {
  stop_exit(waiter)
  event_wait.until("the waiter took the exit", fn() {
    mailbox_support.queued(waiter.pid) == 0
  })
}

/// A wait with one worker or service the test made, run to its report, and what the test's
/// `act` gave during it.
type Run(acted) {
  Run(
    waiter: Asker,
    worker: process.Pid,
    watched: process.Monitor,
    released_ms: Int,
    acted_ms: Int,
    acted: acted,
    report: Report,
  )
}

/// Makes a worker, starts a waiter that waits for it as `on` says, releases it, runs `act`
/// (which sends what the test sends during the wait) and reads the waiter's report.
/// `released_ms` is the node's time before the release, `acted_ms` its time before `act`.
fn run(
  on on: fn(process.Pid) -> asking.Target,
  allows_ms allows_ms: Int,
  allowance_ms allowance_ms: Int,
  act act: fn(Asker, reference.Reference, process.Pid) -> acted,
) -> Run(acted) {
  let worker = ask_support.idle_process()
  let watched = process.monitor(worker)
  let tag = reference.new()
  let waiter =
    start_waiter([Wait(tag:, target: on(worker), allows_ms:, allowance_ms:)])
  let released_ms = ask_support.monotonic_ms()
  release(waiter)
  let acted_ms = ask_support.monotonic_ms()
  let acted = act(waiter, tag, worker)
  Run(
    waiter:,
    worker:,
    watched:,
    released_ms:,
    acted_ms:,
    acted:,
    report: report_of(waiter),
  )
}

fn finish(run: Run(acted)) -> Nil {
  process.kill(run.waiter.pid)
  process.kill(run.worker)
}

/// The stop the wait noted is the time it took the exit plus the allowance: not before the
/// test sent the exit, and not after the wait's end.
fn assert_stop_noted(run: Run(acted), allowance_ms: Int) -> Int {
  let assert Some(stop) = run.report.stop as "the wait noted the stop"
  assert stop >= run.acted_ms + allowance_ms
    as "the stop is the time the exit was taken plus the allowance, never earlier"
  assert stop <= run.report.ended_ms + allowance_ms
    as "the stop is the time the exit was taken plus the allowance, never later than the wait's end"
  stop
}

/// The worker is ended with the stop's reason at a bound, and left running otherwise.
fn assert_worker(run: Run(acted), ended ended: Bool) -> Nil {
  assert run.report.target_alive == !ended
    as "the worker is ended by the wait at a bound, and left running otherwise"
  case ended {
    True -> {
      let reason =
        ask_support.ended(
          watched: run.watched,
          what: "the ended worker's down message",
        )
      assert reason == ask_support.shutdown()
        as "the worker was ended by the wait, as a stop ends it"
    }
    False -> Nil
  }
}

/// A failure message: the row's name and what failed in it.
fn said(what: String, failed: String) -> String {
  what <> ": " <> failed
}

/// The slack a time assertion allows for a loaded machine, in milliseconds.
const slack_ms = 1500

type Case {
  Case(
    what: String,
    on: fn(process.Pid) -> asking.Target,
    allows_ms: Int,
    allowance_ms: Int,
    act: fn(Asker, reference.Reference) -> Nil,
    waited: String,
    stop_after_ms: Option(Int),
    ends_after_ms: Option(Int),
    worker_ended: Bool,
  )
}

pub fn a_worker_wait_outlasts_the_parents_exit_until_the_answer_or_the_bound_test() -> Nil {
  use <- owned_test.run(30_000)
  let worker = fn(pid) { asking.Worker(pid:) }
  let cases = [
    Case(
      what: "an answer and no exit: replied, no stop noted",
      on: worker,
      allows_ms: 8000,
      allowance_ms: 300,
      act: answer,
      waited: "replied the answer",
      stop_after_ms: None,
      ends_after_ms: None,
      worker_ended: False,
    ),
    Case(
      what: "an answer after the exit: replied, the stop noted",
      on: worker,
      allows_ms: 8000,
      allowance_ms: 3000,
      act: fn(waiter, tag) {
        stop_exit(waiter)
        answer(waiter, tag)
      },
      waited: "replied the answer",
      stop_after_ms: Some(3000),
      ends_after_ms: None,
      worker_ended: False,
    ),
    Case(
      what: "the ask's deadline before the bound: the deadline passes, the worker is ended",
      on: worker,
      allows_ms: 300,
      allowance_ms: 5000,
      act: fn(waiter, _tag) { stop_exit(waiter) },
      waited: "the deadline passed",
      stop_after_ms: Some(5000),
      ends_after_ms: Some(300),
      worker_ended: True,
    ),
    Case(
      what: "the bound before the ask's deadline: the deadline passes at the bound, the worker is ended",
      on: worker,
      allows_ms: 8000,
      allowance_ms: 300,
      act: fn(waiter, _tag) { stop_exit(waiter) },
      waited: "the deadline passed",
      stop_after_ms: Some(300),
      ends_after_ms: Some(300),
      worker_ended: True,
    ),
    Case(
      what: "an allowance of 0 ends the wait at the exit and leaves the worker running",
      on: worker,
      allows_ms: 8000,
      allowance_ms: 0,
      act: fn(waiter, _tag) { stop_exit(waiter) },
      waited: "the parent is stopping",
      stop_after_ms: Some(0),
      ends_after_ms: None,
      worker_ended: False,
    ),
    Case(
      what: "a negative allowance acts as 0",
      on: worker,
      allows_ms: 8000,
      allowance_ms: -500,
      act: fn(waiter, _tag) { stop_exit(waiter) },
      waited: "the parent is stopping",
      stop_after_ms: Some(0),
      ends_after_ms: None,
      worker_ended: False,
    ),
    Case(
      what: "a service ends the wait at the exit whatever the allowance",
      on: fn(pid) { asking.Service(pid:) },
      allows_ms: 8000,
      allowance_ms: 3000,
      act: fn(waiter, _tag) { stop_exit(waiter) },
      waited: "the parent is stopping",
      stop_after_ms: Some(3000),
      ends_after_ms: None,
      worker_ended: False,
    ),
  ]
  list.each(cases, fn(case_) {
    let run =
      run(
        on: case_.on,
        allows_ms: case_.allows_ms,
        allowance_ms: case_.allowance_ms,
        act: fn(waiter, tag, _worker) { case_.act(waiter, tag) },
      )
    assert run.report.waited == case_.waited as case_.what
    case case_.stop_after_ms {
      Some(allowance_ms) -> {
        let _stop = assert_stop_noted(run, allowance_ms)
        Nil
      }
      None -> {
        assert run.report.stop == None as said(case_.what, "no stop is noted")
      }
    }
    case case_.ends_after_ms {
      Some(after_ms) -> {
        assert run.report.ended_ms >= run.released_ms + after_ms
          as said(case_.what, "the wait lasted to its bound")
        assert run.report.ended_ms < run.released_ms + after_ms + slack_ms
          as said(case_.what, "the wait ended at its bound")
      }
      None -> Nil
    }
    assert run.report.kept_this == { case_.waited != "replied the answer" }
      as said(case_.what, "an ask that ended without an answer is kept")
    assert run.report.kept_others == False
      as said(case_.what, "no other ask is kept")
    assert_worker(run, ended: case_.worker_ended)
    finish(run)
  })
}

type Disturbance {
  Disturbance(what: String, disturb: fn(Asker) -> Nil)
}

/// The node's time when the waiter had taken the first exit and when the test's disturbance of
/// the wait was made.
type Moments {
  Moments(taken_ms: Int, disturbed_ms: Int)
}

pub fn a_second_exit_and_other_messages_never_move_the_bound_test() -> Nil {
  use <- owned_test.run(30_000)
  // The bound is the allowance after the waiter took the first exit. The disturbance comes
  // `disturbed_after_ms` after that moment, so a bound that moved with it would lie that much
  // later than the first exit's; the time between the two is what a loaded machine may use
  // before a pass turns into a failure, in either direction (the real wait is the node's own
  // clock, which the asks' bounds count: `ask_support.let_pass`).
  let allowance_ms = 3000
  let disturbed_after_ms = 1500
  let rows = [
    Disturbance(what: "a second exit of the parent", disturb: stop_exit),
    Disturbance(what: "an exit of another process", disturb: fn(waiter) {
      let _other =
        process.spawn_unlinked(fn() {
          process.send_abnormal_exit(waiter.pid, atom.create("shutdown"))
        })
      Nil
    }),
    Disturbance(what: "1,000 other messages", disturb: fn(waiter) {
      list.each(list.repeat(Nil, 1000), fn(_) {
        mailbox_support.send_raw(to: waiter.pid, message: Nil)
      })
    }),
  ]
  list.each(rows, fn(row) {
    let run =
      run(
        on: fn(pid) { asking.Worker(pid:) },
        allows_ms: 8000,
        allowance_ms:,
        act: fn(waiter, _tag, _worker) {
          stop_exit_taken(waiter)
          let taken_ms = ask_support.monotonic_ms()
          ask_support.let_pass(ms: disturbed_after_ms)
          row.disturb(waiter)
          Moments(taken_ms:, disturbed_ms: ask_support.monotonic_ms())
        },
      )
    let Moments(taken_ms:, disturbed_ms:) = run.acted
    assert run.report.waited == "the deadline passed"
      as said(row.what, "the wait ended at the first exit's bound")
    let stop = assert_stop_noted(run, allowance_ms)
    assert disturbed_ms < stop
      as said(row.what, "the disturbance came while the wait was still running")
    assert stop <= taken_ms + allowance_ms
      as said(row.what, "the stop is the first exit's, not the disturbance's")
    assert run.report.ended_ms >= run.acted_ms + allowance_ms
      as said(row.what, "the wait lasted to the first exit's bound")
    assert run.report.ended_ms < taken_ms + disturbed_after_ms + allowance_ms
      as said(row.what, "the bound did not move with the disturbance")
    assert_worker(run, ended: True)
    finish(run)
  })
}

type Race {
  Race(
    what: String,
    queued: fn(Asker, reference.Reference) -> Nil,
    allows_ms: Int,
    first: String,
    stop_noted: Bool,
    then_waits_again: Bool,
    exit_left: Bool,
  )
}

pub fn an_answer_and_an_exit_that_race_give_one_outcome_test() -> Nil {
  use <- owned_test.run(20_000)
  let allowance_ms = 300
  let rows = [
    Race(
      what: "the answer queued before the exit",
      queued: fn(waiter, tag) {
        answer(waiter, tag)
        stop_exit(waiter)
      },
      allows_ms: 8000,
      first: "replied the answer",
      stop_noted: False,
      then_waits_again: False,
      exit_left: True,
    ),
    Race(
      what: "the answer queued after the exit",
      queued: fn(waiter, tag) {
        stop_exit(waiter)
        answer(waiter, tag)
      },
      allows_ms: 8000,
      first: "replied the answer",
      stop_noted: True,
      then_waits_again: False,
      exit_left: False,
    ),
    Race(
      what: "the answer queued when the ask's deadline has passed, with no exit: dropped as late, answering no other ask",
      queued: fn(waiter, tag) { answer(waiter, tag) },
      allows_ms: -1,
      first: "the deadline passed",
      stop_noted: False,
      then_waits_again: True,
      exit_left: False,
    ),
  ]
  list.each(rows, fn(row) {
    let first_worker = ask_support.idle_process()
    let second_worker = ask_support.idle_process()
    let first_tag = reference.new()
    let first =
      Wait(
        tag: first_tag,
        target: asking.Worker(pid: first_worker),
        allows_ms: row.allows_ms,
        allowance_ms:,
      )
    let second =
      Wait(
        tag: reference.new(),
        target: asking.Worker(pid: second_worker),
        allows_ms: 300,
        allowance_ms: 0,
      )
    let waiter =
      start_waiter(case row.then_waits_again {
        True -> [first, second]
        False -> [first]
      })
    // Everything the row queues is in the mailbox before the waiter begins its wait.
    let queued_ms = ask_support.monotonic_ms()
    row.queued(waiter, first_tag)
    release(waiter)
    let report = report_of(waiter)
    assert report.waited == row.first
      as said(row.what, "the first wait's one outcome")
    case row.stop_noted {
      True -> {
        let assert Some(stop) = report.stop
          as said(row.what, "the stop is noted")
        assert stop >= queued_ms + allowance_ms
          as said(row.what, "the stop is the exit's time plus the allowance")
      }
      False -> {
        assert report.stop == None as said(row.what, "no stop is noted")
      }
    }
    assert report.kept_this == { row.first != "replied the answer" }
      as said(row.what, "only an ask that ended without an answer is kept")
    assert report.kept_others == False as said(row.what, "no other ask is kept")
    case row.then_waits_again {
      True -> {
        let again = report_of(waiter)
        assert again.waited == "the deadline passed"
          as said(row.what, "the late answer was not taken as the next ask's")
        assert again.kept_this
          as said(row.what, "the next ask, which got no answer, is kept")
        assert again.kept_others == False
          as said(row.what, "the late answer's ask was dropped from the kept")
      }
      False -> Nil
    }
    assert exit_left(waiter) == row.exit_left
      as said(
        row.what,
        "the exit is taken once, by the wait or by the shell after it",
      )
    process.kill(waiter.pid)
    process.kill(first_worker)
    process.kill(second_worker)
  })
}

type Order {
  Order(
    what: String,
    act: fn(Asker, process.Pid) -> Nil,
    stop_noted: Bool,
    exit_left: Bool,
  )
}

pub fn a_worker_that_dies_before_or_after_the_exit_ends_the_wait_at_once_test() -> Nil {
  use <- owned_test.run(20_000)
  let allowance_ms = 3000
  let rows = [
    Order(
      what: "the worker ends before the exit",
      act: fn(_waiter, worker) { process.kill(worker) },
      stop_noted: False,
      exit_left: True,
    ),
    Order(
      what: "the worker ends after the exit",
      act: fn(waiter, worker) {
        stop_exit_taken(waiter)
        process.kill(worker)
      },
      stop_noted: True,
      exit_left: False,
    ),
  ]
  list.each(rows, fn(row) {
    let run =
      run(
        on: fn(pid) { asking.Worker(pid:) },
        allows_ms: 8000,
        allowance_ms:,
        act: fn(waiter, _tag, worker) { row.act(waiter, worker) },
      )
    assert run.report.waited == "the target ended"
      as said(row.what, "the wait ends at once with the worker")
    assert run.report.ended_ms < run.acted_ms + slack_ms
      as said(row.what, "the wait did not wait on for the bound")
    assert run.report.kept_this == False
      as said(row.what, "nothing is kept for a worker that has ended")
    assert run.report.kept_others == False
      as said(row.what, "no other ask is kept")
    case row.stop_noted {
      True -> {
        let _stop = assert_stop_noted(run, allowance_ms)
        Nil
      }
      False -> {
        assert run.report.stop == None
          as said(row.what, "no stop is noted when the wait took no exit")
        // The exit comes after the wait: the shell takes it from its mailbox as it does today.
        stop_exit(run.waiter)
      }
    }
    assert exit_left(run.waiter) == row.exit_left
      as said(
        row.what,
        "the exit stays in the mailbox for the shell when the wait did not take it",
      )
    finish(run)
  })
}
