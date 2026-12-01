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
////   deadline_ms = real_deadline_ms(taken_ms, input's Now, ask)
////   start     ─▶ Decided(NotRunning)      directory said no process is there   at once
////             ─▶ Decided(NoAnswerInTime)  lookup got no reply by the deadline  at once
////             ─▶ Waiting(tag, target)    the request was sent
////   wait      ─▶ monitor pid, then a selective receive on the answers subject,
////                the monitor and the trapped exits, until deadline_ms:
////                Replied(answer)  the tag's answer         monitor dropped
////                TargetEnded      the monitor's DOWN        nothing kept
////                ParentStopping   the parent's exit         tag and monitor kept
////                DeadlinePassed   the node's clock         tag and monitor kept, a worker ended
////   outcome   ─▶ Answer / EndedBeforeAnswer / StoppedWaiting / NoAnswerInTime
//// the shell takes `Answered(ask, outcome)` as the next input
//// ```
////
//// - **The wait is selective.** Only the answers subject, the target's monitor and the
////   trapped exits are received; every other message stays in the mailbox in arrival
////   order and is taken after the outcome. Another process's exit is skipped.
//// - **The deadline is the node's**: `real_deadline_ms` counts the time the ask allows
////   from the node's time for the input, so a replay's recorded clock only carries the
////   time allowed; no stream of other messages puts it off (`receive_until`).
//// - **Kept.** An ask that ended at its deadline or at the parent's stop keeps its tag and
////   its monitor until its target answers (`drop_late`: no input for the rule) or ends
////   (`ended`). An answer whose tag is kept or unknown is dropped; the tag is a reference,
////   so it is never another ask's.
//// - **A worker** an ask went to is ended at the deadline (`service.end_worker`); a service
////   is left running.
//// - **A stop** (the parent's exit) ends the wait as `ParentStopping`; the shell keeps the
////   stop and gives `Stopping` after the next step that ends without an ask, and a later
////   ask of that step gets `StoppedWaiting` with no call to the directory.

import genesis_prime/platform/service/service.{type Sent}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  type Ask, type Now, type Outcome, Answer, EndedBeforeAnswer, NoAnswerInTime,
  NotRunning, StoppedWaiting,
}
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Monitor, type Pid, type Selector, type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/list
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
/// answer.
pub type Finished(answer) {
  Finished(waited: Waited(answer), kept: Kept)
}

/// The ask's deadline on the node's own monotonic clock: the time the ask allows
/// from the `Now` of the input whose step made it (the ask's deadline less that
/// input's monotonic time), counted from the node's time for the input
/// (`taken_ms`). In the server the two clocks are one reading and this is the
/// ask's own deadline; in a replay the input's `Now` comes from the recording, so
/// only the time allowed carries over.
pub fn real_deadline_ms(
  taken_ms taken_ms: Int,
  at at: Now,
  ask ask: Ask(request),
) -> Int {
  taken_ms + ask.deadline_ms - at.monotonic_ms
}

/// Makes the ask through the directory, whose reply sends the answer to
/// `answers` tagged with a new reference, given the ask's deadline on the node's
/// clock so a lookup on the way ends by it.
pub fn start(
  directory directory: fn(request, Int, fn(answer) -> Nil) -> Result(Sent, Nil),
  request request: request,
  deadline_ms deadline_ms: Int,
  answers answers: Subject(#(Reference, answer)),
) -> Start(answer) {
  let tag = reference.new()
  let reply = fn(answer) { process.send(answers, #(tag, answer)) }
  case directory(request, deadline_ms, reply) {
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
/// answers subject, the target's monitor and the exits (the parent's ends the wait, another
/// process's is skipped) until `deadline_ms` on the node's clock, so every other message
/// stays in the mailbox in arrival order. An answer to the ask drops its monitor; the
/// answer of a kept ask is dropped with its monitor, that of no kept ask as it is. An ask
/// that ends at its deadline or the parent's exit is kept, and a worker is ended.
pub fn wait(
  answers answers: Subject(#(Reference, answer)),
  tag tag: Reference,
  target target: Target,
  parent parent: Pid,
  kept kept: Kept,
  deadline_ms deadline_ms: Int,
) -> Finished(answer) {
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
  let #(waited, kept) =
    wait_until(selector:, tag:, monitor:, kept:, deadline_ms:)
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
  Finished(waited:, kept:)
}

/// Receives until the deadline on the node's own monotonic clock
/// (`receive_until`), so no stream of other messages puts the deadline off and
/// the wait ends within the time the ask allowed.
fn wait_until(
  selector selector: Selector(Heard(answer)),
  tag tag: Reference,
  monitor monitor: Monitor,
  kept kept: Kept,
  deadline_ms deadline_ms: Int,
) -> #(Waited(answer), Kept) {
  case
    receive_until(selector:, deadline_ms:, skip: fn(heard) {
      case heard {
        OtherGone -> True
        AnswerHeard(..) | TargetDown | ParentGone -> False
      }
    })
  {
    Ok(AnswerHeard(tag: heard, answer:)) if heard == tag -> {
      process.demonitor_process(monitor)
      #(Replied(answer:), kept)
    }
    Ok(AnswerHeard(tag: heard, ..)) ->
      wait_until(
        selector:,
        tag:,
        monitor:,
        kept: drop_late(kept:, tag: heard),
        deadline_ms:,
      )
    Ok(TargetDown) -> #(TargetEnded, kept)
    Ok(ParentGone) -> #(ParentStopping, kept)
    Ok(OtherGone) -> wait_until(selector:, tag:, monitor:, kept:, deadline_ms:)
    Error(Nil) -> #(DeadlinePassed, kept)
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
