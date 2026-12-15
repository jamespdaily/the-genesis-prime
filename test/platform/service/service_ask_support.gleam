//// What the tests of the service shell's asks share: a service of the asking rule
//// (`asking_service_rule`) started with a directory the test gives, whose every
//// input and step is told to a subject the test reads, and the directory that
//// reaches the gate, another asking service or a worker that never answers.

import genesis_prime/platform/service/service.{type Call, type Sent}
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/step.{
  type Address, type Event, type ServiceEffect, type ServiceEvent, type Step,
  Rule,
}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/option.{type Option, None}
import gleam/otp/supervision.{type ChildSpecification}
import platform/service/asking_service_rule.{
  type Answer, type Message, type Outgoing, type Request, FromGate, FromPeer,
  LookupGotNoReply, OfGate, OfPeer, ToAWorkerThatNeverAnswers, Unreachable,
}
import support/driven_time
import support/gate_rule
import tools/open_wait

/// One input the service's rule took and the step it returned.
pub type Observed =
  #(
    Event(ServiceEvent(Message, Answer)),
    Step(Request, ServiceEffect(Outgoing)),
  )

/// What a service of the asking rule is started with.
pub type Setup {
  Setup(
    /// The ask the rule makes in its `Started` step, with the time it allows.
    start_ask: Option(#(Request, Int)),
    directory: fn(Request, Deadline, fn(Answer) -> Nil) -> Result(Sent, Nil),
    reach: service.Reach(Outgoing),
    time: service_shell.ServiceTime,
    shutdown_ms: Int,
    /// Told each input the rule took, and its step.
    observed: Subject(Observed),
  )
}

/// A setup on a driven clock of its own, whose node clock is the real one, that
/// reaches nothing, no ask at its start and a shutdown time of a second.
pub fn setup(
  directory directory: fn(Request, Deadline, fn(Answer) -> Nil) ->
    Result(Sent, Nil),
  observed observed: Subject(Observed),
) -> Setup {
  Setup(
    start_ask: None,
    directory:,
    reach: service.watch_only(locate: fn(_address) { Error(Nil) }),
    time: driven_time.service_time(driven_time.new()),
    shutdown_ms: 1000,
    observed:,
  )
}

/// The settings the shell is started with.
pub fn settings(
  setup setup: Setup,
) -> service_shell.Settings(
  asking_service_rule.Settings,
  asking_service_rule.State,
  Request,
  Message,
  Answer,
  Outgoing,
) {
  service_shell.Settings(
    rule: Rule(
      name: "asking_service_rule",
      settings: setup.start_ask,
      new: asking_service_rule.new,
      step: fn(state, input) {
        let #(state, taken) = asking_service_rule.step(state, input)
        process.send(setup.observed, #(input.event, taken))
        #(state, taken)
      },
    ),
    reach: setup.reach,
    directory: setup.directory,
    shutdown_ms: setup.shutdown_ms,
    found_at: None,
    time: setup.time,
  )
}

/// A service with no name, started by the calling process, which is its parent: an
/// exit signal of the parent is the stop. The link is dropped so a crash does not
/// end the test.
pub fn start(setup setup: Setup) -> Subject(Call(Message, Outgoing)) {
  let assert Ok(started) = service_shell.start_unnamed(settings(setup:))
    as "the service of the asking rule starts at once, whatever its start step asks"
  let assert Ok(pid) = process.subject_owner(started.data)
  process.unlink(pid)
  started.data
}

/// The service as a permanent child of a supervisor, registered as `name`.
pub fn supervised(
  name name: Name(Call(Message, Outgoing)),
  setup setup: Setup,
) -> ChildSpecification(Nil) {
  service_shell.supervised(name:, settings: settings(setup:))
}

/// A call made to a service: the subject its reply arrives on and a monitor of the
/// service, so a test that waits for the reply stops waiting, and fails, when the
/// service ends without one.
pub type Awaiting {
  Awaiting(replies: Subject(Outgoing), service: process.Monitor)
}

/// Calls the service and gives what its reply is waited for on.
pub fn call(
  service service: Subject(Call(Message, Outgoing)),
  message message: Message,
) -> Awaiting {
  let replies = process.new_subject()
  let assert Ok(_sent) =
    service.call_subject(service, message, fn(answer) {
      process.send(replies, answer)
    })
    as "the call reached the service"
  let assert Ok(pid) = process.subject_owner(service) as "the service runs"
  Awaiting(replies:, service: process.monitor(pid))
}

/// Calls the named service and gives what its reply is waited for on.
pub fn call_named(
  name name: Name(Call(Message, Outgoing)),
  message message: Message,
) -> Awaiting {
  let replies = process.new_subject()
  let assert Ok(_sent) =
    service.call(name, message, fn(answer) { process.send(replies, answer) })
    as "the call reached the service"
  let assert Ok(pid) = process.named(name) as "the service runs"
  Awaiting(replies:, service: process.monitor(pid))
}

/// The reply, waited for without a limit of its own; the service's end before it
/// replies fails the test.
pub fn reply(from awaiting: Awaiting) -> Outgoing {
  let selector =
    process.new_selector()
    |> process.select_map(awaiting.replies, Ok)
    |> process.select_specific_monitor(awaiting.service, fn(_down) {
      Error(Nil)
    })
  let assert Ok(reply) =
    open_wait.selected(selector:, what: "the service's reply")
    as "the service ended before it replied"
  process.demonitor_process(awaiting.service)
  reply
}

/// The next input the rule took, waited for without a limit of its own.
pub fn took(from observed: Subject(Observed)) -> Observed {
  open_wait.received(from: observed, what: "the next input the rule took")
}

/// A directory that reaches the gate by its name and another asking service by
/// its name when it has one; a request that none holds is `NotRunning`, a lookup
/// with no reply is `NoReplyInTime`, a worker that never answers is started and
/// reported to `workers`. Each request is first reported to `calls`.
pub fn directory(
  gate gate: Name(Call(gate_rule.Message, gate_rule.Answer)),
  peer peer: Option(Name(Call(Message, Outgoing))),
  calls calls: Subject(Request),
  workers workers: Subject(Pid),
) -> fn(Request, Deadline, fn(Answer) -> Nil) -> Result(Sent, Nil) {
  fn(request, _deadline_ms, send_answer) {
    process.send(calls, request)
    case request, peer {
      OfGate(message), _ ->
        service.call(gate, message, fn(answer) { send_answer(FromGate(answer)) })
      OfPeer(message), option.Some(peer) ->
        service.call(peer, message, fn(answer) { send_answer(FromPeer(answer)) })
      OfPeer(_), None -> Error(Nil)
      Unreachable, _ -> Error(Nil)
      LookupGotNoReply, _ -> Ok(service.NoReplyInTime)
      ToAWorkerThatNeverAnswers, _ -> {
        let worker = process.spawn_unlinked(process.sleep_forever)
        process.send(workers, worker)
        Ok(service.ToWorker(worker))
      }
    }
  }
}

/// A setup used with a driven clock `time` so that a test can read the node's
/// time against it.
pub fn driven(setup setup: Setup, time time: driven_time.Time) -> Setup {
  Setup(..setup, time: driven_time.service_time(time))
}

/// The address of nothing the tests find: a watch of it ends at once.
pub fn nowhere() -> Address {
  step.Sessions
}

/// A clock a test sets.
pub type Clock

@external(erlang, "service_ask_support_ffi", "new_clock")
pub fn new_clock(value: Int) -> Clock

@external(erlang, "service_ask_support_ffi", "set_clock")
pub fn set_clock(clock: Clock, value: Int) -> Nil

@external(erlang, "service_ask_support_ffi", "read_clock")
fn read_clock(clock: Clock) -> Int

/// The setup with the node's time for every input read from `clock`, which the test
/// sets.
pub fn on_the_set_clock(setup setup: Setup, clock clock: Clock) -> Setup {
  Setup(
    ..setup,
    time: service_shell.ServiceTime(..setup.time, node_monotonic_ms: fn(_now) {
      read_clock(clock)
    }),
  )
}
