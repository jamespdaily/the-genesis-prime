//// The ask machinery both shells share: a process whose rule ended a step in
//// an ask (`EffectsThenAsk`) makes the ask through its directory, waits for its
//// outcome and keeps an ask that ended without an answer, so a late answer is
//// dropped and never taken for a newer ask's. It holds no rule type and no shell
//// state: the connection shell (genesis_prime/platform/socket/shell) and the service
//// shell (genesis_prime/platform/service/shell) each keep their own `Running`, their own
//// input and their own clock lines, and call this module between them.
////
//// ```
//// step ends in EffectsThenAsk ─▶ the shell carries out the effects, in order
////   deadline = real_deadline(taken_ms, input's Now, ask)
////   start     ─▶ Decided(NotRunning)      directory said no process is there   at once
////             ─▶ Decided(NoAnswerInTime)  lookup got no reply by the deadline  at once
////             ─▶ Waiting(tag, target)    the request was sent
////   wait      ─▶ monitor pid, then a selective receive on the answers subject,
////                the monitor and the trapped exits, until the deadline:
////                Replied(answer)  the tag's answer         monitor dropped
////                TargetEnded      the monitor's DOWN        nothing kept
////                ParentStopping   the parent's exit         tag and monitor kept
////                DeadlinePassed   the node's clock         tag and monitor kept, a worker ended
////              ─▶ Finished(waited, kept, stop): `stop` is Some once the wait took the parent's first exit
////   outcome   ─▶ Answer / EndedBeforeAnswer / StoppedWaiting / NoAnswerInTime
//// the shell takes `Answered(ask, outcome)` as the next input, and notes the stop from `stop`
//// ```
////
//// - **The wait is selective.** Only the answers subject, the target's monitor and the
////   trapped exits are received; every other message stays in the mailbox in arrival
////   order and is taken after the outcome. Another process's exit is skipped.
//// - **The deadline is the node's**: `real_deadline` counts the time the ask allows
////   from the node's time for the input, so a replay's recorded clock only carries the
////   time allowed; no stream of other messages puts it off (`receive_until`).
//// - **Kept.** An ask that ended at its deadline or at the parent's stop keeps its tag and
////   its monitor until its target answers (`drop_late`: no input for the rule) or ends
////   (`ended`). An answer whose tag is kept or unknown is dropped; the tag is a reference,
////   so it is never another ask's.
//// - **A worker** an ask went to is ended at the deadline (`service.end_worker`); a service
////   is left running.
//// - **A stop** is the parent's first exit the wait takes. `Finished.stop` holds the node's
////   time of that exit plus the wait's `stop_allowance_ms`, whatever the wait ended with. A
////   wait on a worker with an allowance above 0 goes on after the exit, to the answer, the
////   worker's end or the bound (`wait`); a wait on a service, or with no allowance, ends at
////   the exit as `ParentStopping`. The shell keeps the stop and gives `Stopping` after the
////   next step that ends without an ask, and a later ask of that step gets `StoppedWaiting`
////   with no call to the directory.

import genesis_prime/platform/service/service.{type Sent}
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  type Ask, type Now, type Outcome, Answer, EndedBeforeAnswer, NoAnswerInTime,
  NotRunning, StoppedWaiting,
}
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Monitor, type Pid, type Selector, type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The asks of one process that ended without an answer and whose target has not
/// answered or ended since: each ask's tag with the monitor of its target.
pub opaque type Kept {
  Kept(monitors: Dict(Reference, Monitor))
}

/// No ask kept.
pub fn no_kept() -> Kept {
  Kept(monitors: dict.new())
}

/// What the directory made of an ask.
pub type Start(answer) {
  /// The ask's outcome is known without a wait.
  Decided(outcome: Outcome(answer))
  /// The request went to `target`; its answer comes tagged `tag`.
  Waiting(tag: Reference, target: Target)
}

/// The process a request went to, which is running: a lookup that got no reply
/// has no target (`Decided`).
pub type Target {
  /// A long-lived service: at the deadline it is left running.
  Service(pid: Pid)
  /// A worker started for this ask alone: at the deadline it is ended.
  Worker(pid: Pid)
}

fn pid_of(target: Target) -> Pid {
  case target {
    Service(pid:) | Worker(pid:) -> pid
  }
}

/// How a wait ended.
pub type Waited(answer) {
  Replied(answer: answer)
  TargetEnded
  ParentStopping
  DeadlinePassed
}

/// A wait's end and the asks kept after it: those kept before, less any whose
/// answer the wait took from the subject, and this ask when it ended without an
/// answer. `stop` is the node's monotonic time of the first exit of the parent the wait
/// took plus its `stop_allowance_ms`, whatever the wait ended with. It is no promise
/// about when the process ends (the supervisor counts from sending the exit, and a
/// service's shell counts its own deadline), and it may lie after the ask's own deadline,
/// which ends the wait sooner. It is `None` when the wait took no exit; an exit that
/// came after the wait stays in the mailbox, where the shell takes it as it takes any exit.
pub type Finished(answer) {
  Finished(waited: Waited(answer), kept: Kept, stop: Option(Int))
}

/// The ask's deadline on the node's own monotonic clock: the time the ask allows
/// from the `Now` of the input whose step made it (the ask's deadline less that
/// input's monotonic time), counted from the node's time for the input
/// (`taken_ms`). In the server the two clocks are one reading and this is the
/// ask's own deadline; in a replay the input's `Now` comes from the recording, so
/// only the time allowed carries over.
pub fn real_deadline(
  taken_ms taken_ms: Int,
  at at: Now,
  ask ask: Ask(request),
) -> Deadline {
  deadline.ending_at(ends_at_ms: taken_ms + ask.deadline_ms - at.monotonic_ms)
}

/// A time on the node's own clock as the clock of the input `at` reads it, given the
/// node's time for that input (`taken_ms`): the inverse of `real_deadline`. In the
/// server the two clocks are one reading and the time is its own.
pub fn input_time_ms(
  node_ms node_ms: Int,
  taken_ms taken_ms: Int,
  at at: Now,
) -> Int {
  at.monotonic_ms + node_ms - taken_ms
}

/// Makes the ask through the directory, whose reply sends the answer to
/// `answers` tagged with a new reference, given the ask's deadline on the node's
/// clock so a lookup on the way ends by it.
pub fn start(
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(Sent, Nil),
  request request: request,
  deadline due: Deadline,
  answers answers: Subject(#(Reference, answer)),
) -> Start(answer) {
  let tag = reference.new()
  let reply = fn(answer) { process.send(answers, #(tag, answer)) }
  case directory(request, due, reply) {
    Error(Nil) -> Decided(outcome: NotRunning)
    Ok(service.NoReplyInTime) -> Decided(outcome: NoAnswerInTime)
    Ok(service.ToService(pid:)) -> Waiting(tag:, target: Service(pid:))
    Ok(service.ToWorker(pid:)) -> Waiting(tag:, target: Worker(pid:))
  }
}

/// What an ask's wait heard.
type Heard(answer) {
  AnswerHeard(tag: Reference, answer: answer)
  TargetDown
  ParentGone
  OtherGone
}

/// Monitors the target and waits for the ask's outcome by a selective receive of the
/// answers subject, the target's monitor and the exits, until the `deadline` on the node's
/// clock, so every other message stays in the mailbox in arrival order. An answer to the
/// ask drops its monitor; the answer of a kept ask is dropped with its monitor, that of no
/// kept ask as it is. An ask that ends at its deadline or at the parent's exit is kept by its
/// tag and monitor; a worker is ended at a deadline, not at the exit.
///
/// `stop_allowance_ms` is how long after the parent's first exit a worker's answer is
/// waited for; an allowance of 0 or less acts as 0. The bound of a wait that took that exit
/// is `stop`, the time it took the exit plus the allowance, or the deadline when that is
/// sooner. What the wait does:
/// - **The parent's first exit**: noted as `stop`. On a worker with an allowance above 0 the
///   wait goes on to the answer, the worker's end or the bound; on a service, or with an
///   allowance of 0, it ends as `ParentStopping` and the worker is left running. An exit
///   after the answer or the worker's end is not taken: it stays in the mailbox.
/// - **A second exit of the parent, or an exit of another process**: skipped; neither moves
///   `stop` or the bound.
/// - **The worker's end**: `TargetEnded` at once, whether the exit came before it or not;
///   `stop` is set only when the wait took the exit first.
/// - **The bound passed**: `DeadlinePassed`, the worker ended, the tag and monitor kept; the
///   rule's outcome is `NoAnswerInTime` whichever bound it was.
/// - **An answer when the bound passes**: `Replied` when the receive reaches it before it
///   reads the bound as passed; after that it is dropped as a late answer by its kept tag.
///   The wait ends with one outcome either way.
pub fn wait(
  answers answers: Subject(#(Reference, answer)),
  tag tag: Reference,
  target target: Target,
  parent parent: Pid,
  kept kept: Kept,
  deadline due: Deadline,
  stop_allowance_ms stop_allowance_ms: Int,
) -> Finished(answer) {
  let deadline_ms = deadline.ends_at_ms(due)
  let stop_allowance_ms = int.max(stop_allowance_ms, 0)
  let monitor = process.monitor(pid_of(target))
  let selector =
    process.new_selector()
    |> process.select_map(answers, fn(reply) {
      AnswerHeard(tag: reply.0, answer: reply.1)
    })
    |> process.select_specific_monitor(monitor, fn(_down) { TargetDown })
    |> process.select_trapped_exits(fn(exit) {
      case exit.pid == parent {
        True -> ParentGone
        False -> OtherGone
      }
    })
  let keeps_waiting = case target {
    Worker(..) -> stop_allowance_ms > 0
    Service(..) -> False
  }
  let #(waited, kept, stop) =
    wait_until(
      selector:,
      tag:,
      monitor:,
      kept:,
      deadline_ms:,
      stop: None,
      stop_allowance_ms:,
      keeps_waiting:,
    )
  let kept = case waited {
    Replied(..) | TargetEnded -> kept
    DeadlinePassed -> {
      case target {
        Worker(pid:) -> service.end_worker(service.ToWorker(pid:))
        // A service shell drops an exit signal that is not its parent's
        // (genesis_prime/platform/service/shell), so ending it would do nothing.
        Service(..) -> Nil
      }
      keep(kept:, tag:, monitor:)
    }
    ParentStopping -> keep(kept:, tag:, monitor:)
  }
  Finished(waited:, kept:, stop:)
}

/// Receives until the wait's bound on the node's own monotonic clock
/// (`receive_until`), so no stream of other messages puts the bound off and the
/// wait ends within the time allowed. The bound is `deadline_ms` until the parent's
/// first exit is taken, then the sooner of `deadline_ms` and `stop`; `stop` is the
/// time of that exit plus the allowance. Returns the wait's end, the asks kept and `stop`.
fn wait_until(
  selector selector: Selector(Heard(answer)),
  tag tag: Reference,
  monitor monitor: Monitor,
  kept kept: Kept,
  deadline_ms deadline_ms: Int,
  stop stop: Option(Int),
  stop_allowance_ms stop_allowance_ms: Int,
  keeps_waiting keeps_waiting: Bool,
) -> #(Waited(answer), Kept, Option(Int)) {
  let bound_ms = case stop {
    Some(stop_ms) -> int.min(deadline_ms, stop_ms)
    None -> deadline_ms
  }
  let again = fn(kept, stop) {
    wait_until(
      selector:,
      tag:,
      monitor:,
      kept:,
      deadline_ms:,
      stop:,
      stop_allowance_ms:,
      keeps_waiting:,
    )
  }
  case
    receive_until(selector:, deadline_ms: bound_ms, skip: fn(heard) {
      case heard {
        OtherGone -> True
        AnswerHeard(..) | TargetDown | ParentGone -> False
      }
    })
  {
    Ok(AnswerHeard(tag: heard, answer:)) if heard == tag -> {
      process.demonitor_process(monitor)
      #(Replied(answer:), kept, stop)
    }
    Ok(AnswerHeard(tag: heard, ..)) -> again(drop_late(kept:, tag: heard), stop)
    Ok(TargetDown) -> #(TargetEnded, kept, stop)
    Ok(ParentGone) ->
      case stop {
        Some(_) -> again(kept, stop)
        None -> {
          let stop = Some(runtime.monotonic_ms() + stop_allowance_ms)
          case keeps_waiting {
            True -> again(kept, stop)
            False -> #(ParentStopping, kept, stop)
          }
        }
      }
    Ok(OtherGone) -> again(kept, stop)
    Error(Nil) -> #(DeadlinePassed, kept, stop)
  }
}

/// Keeps an ask's tag and monitor until its target answers or ends.
fn keep(kept kept: Kept, tag tag: Reference, monitor monitor: Monitor) -> Kept {
  Kept(monitors: dict.insert(kept.monitors, tag, monitor))
}

/// The outcome the rule is given for the way the wait ended.
pub fn outcome(waited: Waited(answer)) -> Outcome(answer) {
  case waited {
    Replied(answer:) -> Answer(answer:)
    TargetEnded -> EndedBeforeAnswer
    DeadlinePassed -> NoAnswerInTime
    ParentStopping -> StoppedWaiting
  }
}

/// Drops the kept ask tagged `tag`, with its monitor: its target answered after
/// the ask's outcome, which gives the rule no input. An answer of no kept ask is
/// dropped as it is.
pub fn drop_late(kept kept: Kept, tag tag: Reference) -> Kept {
  case dict.get(kept.monitors, tag) {
    Ok(monitor) -> {
      process.demonitor_process(monitor)
      Kept(monitors: dict.delete(kept.monitors, tag))
    }
    Error(Nil) -> kept
  }
}

/// The end of a kept ask's target: the kept ask is forgotten. `Error(Nil)` when
/// the monitor is no kept ask's, so the shell reads it as another end.
pub fn ended(kept kept: Kept, monitor monitor: Monitor) -> Result(Kept, Nil) {
  dict.to_list(kept.monitors)
  |> list.find(fn(entry) { entry.1 == monitor })
  |> result.map(fn(entry) {
    Kept(monitors: dict.delete(kept.monitors, entry.0))
  })
}

/// Receives the next message the selector takes that `skip` does not say to
/// pass over, until `deadline_ms`, an absolute time on the node's monotonic
/// clock that is read again after each message passed over, so no stream of
/// messages puts the deadline off. `Error(Nil)` when the deadline passes first,
/// also when it has already passed.
fn receive_until(
  selector selector: Selector(heard),
  deadline_ms deadline_ms: Int,
  skip skip: fn(heard) -> Bool,
) -> Result(heard, Nil) {
  let remaining = deadline_ms - runtime.monotonic_ms()
  case remaining <= 0 {
    True -> Error(Nil)
    False ->
      case process.selector_receive(selector, within: remaining) {
        Ok(heard) ->
          case skip(heard) {
            True -> receive_until(selector:, deadline_ms:, skip:)
            False -> Ok(heard)
          }
        Error(Nil) -> Error(Nil)
      }
  }
}
