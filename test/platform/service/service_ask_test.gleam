//// The service shell's asks, proven on a service of the asking rule
//// (`asking_service_rule`) and the gate. Expected values come from these places.
//// - The ask contract in the doc comments of `genesis_prime/platform/step/asking` and
////   `genesis_prime/platform/service/shell`: the step's effects first, then the ask; the
////   outcome as the next input, `ServiceAnswered`; what reaches the service
////   meanwhile waits in its mailbox in arrival order.
//// - The connection shell's asks, which `ask_test` proves and these rows repeat
////   for a service: each outcome and when it comes, a late answer, a stop.
//// - OTP's supervisor: a permanent child that crashes is restarted from its rule's
////   `new`, and a process that ends gives each monitor its DOWN.
//// Every wait is for an event with a deadline a passing test never reaches, except
//// where a test is about a deadline passing: those asks allow 300 milliseconds of the
//// node's own time and assert that at least that much has passed.

import genesis_prime/platform/service/service
import genesis_prime/platform/step/deadline
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  Answer, AskId, Asked, CallerId, CreatureNotStarted, EndedBeforeAnswer,
  NoAnswerInTime, NotRunning, OwnEvent, ServiceAnswered, ServiceTimerFired,
  Started, StoppedWaiting, Stopping, Told, WatchEnded, WatchId,
}
import gleam/erlang/process.{type Name, type Pid}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/service/asking_service_rule.{
  Ask, AskAfterStartingCreature, AskThen, Echo, FromGate, FromPeer,
  LookupGotNoReply, Note, OfGate, OfPeer, Outcomed, Plain, StartTimer,
  ToAWorkerThatNeverAnswers, WatchAt,
}
import platform/service/service_ask_support.{type Observed}
import platform/service/service_shell_creature_test
import root/ask_support
import support/already_there
import support/driven_time
import support/event_wait
import support/gate_rule
import support/mailbox_support
import tools/open_wait
import tools/owned_test

/// How long an ask whose deadline is meant to pass allows, in milliseconds.
const short = 300

/// An ask that allows more time than a passing test takes.
const patient = 60_000

/// The gate as a supervised child, which never answers an ask until its key is
/// opened.
fn started_gate() -> #(
  Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  Pid,
) {
  let gate = process.new_name("gate")
  let tree =
    ask_support.start_tree(ask_support.gate(
      name: gate,
      shutdown_ms: 1000,
      time: driven_time.new(),
    ))
  #(gate, tree)
}

/// The service's pid.
fn pid_of(
  service: process.Subject(
    service.Call(asking_service_rule.Message, asking_service_rule.Outgoing),
  ),
) -> Pid {
  let assert Ok(pid) = process.subject_owner(service) as "the service runs"
  pid
}

pub fn a_service_rule_that_asks_has_its_effects_carried_out_before_the_ask_is_made_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let observed = process.new_subject()
  let order = process.new_subject()
  let inner =
    service_ask_support.directory(
      gate:,
      peer: None,
      calls: process.new_subject(),
      workers: process.new_subject(),
    )
  let setup =
    service_ask_support.setup(
      directory: fn(request, deadline, reply) {
        process.send(order, "the ask")
        inner(request, deadline, reply)
      },
      observed:,
    )
  let setup =
    service_ask_support.Setup(
      ..setup,
      reach: service.Reach(..setup.reach, send: fn(_to, _message) {
        process.send(order, "the step's send")
        Ok(Nil)
      }),
    )
  let service = service_ask_support.start(setup:)
  let replies =
    service_ask_support.call(
      service:,
      message: Ask(OfGate(gate_rule.Echo(1)), patient),
    )
  let _outcome = service_ask_support.reply(from: replies)
  assert open_wait.received(from: order, what: "the first of the two")
    == "the step's send"
    as "the step's effect was carried out first"
  assert open_wait.received(from: order, what: "the second of the two")
    == "the ask"
    as "and the ask was made after it"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn an_answer_reaches_a_service_rule_as_answered_with_its_ask_id_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let observed = process.new_subject()
  let setup =
    service_ask_support.setup(
      directory: service_ask_support.directory(
        gate:,
        peer: None,
        calls: process.new_subject(),
        workers: process.new_subject(),
      ),
      observed:,
    )
  let service = service_ask_support.start(setup:)
  let replies =
    service_ask_support.call(
      service:,
      message: Ask(OfGate(gate_rule.Echo(7)), patient),
    )
  assert service_ask_support.reply(from: replies)
    == Outcomed(ask: 1, outcome: Answer(FromGate(gate_rule.Echoed(7))))
    as "the rule took the outcome of ask 1 and replied with it"
  let assert #(OwnEvent(Started), _) = service_ask_support.took(from: observed)
  let assert #(
    OwnEvent(Asked(caller: CallerId(1), ..)),
    step.EffectsThenAsk(..),
  ) = service_ask_support.took(from: observed)
    as "the call ended its step in an ask"
  let assert #(
    OwnEvent(ServiceAnswered(
      ask: AskId(1),
      outcome: Answer(FromGate(gate_rule.Echoed(7))),
    )),
    _,
  ) = service_ask_support.took(from: observed)
    as "the next input is the outcome, with the ask's id"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

/// Asks a service of the asking rule one ask on the node's clock and gives its
/// outcome, with the milliseconds the ask took, the workers the directory started
/// and the gate's name.
fn one_ask(
  request request: asking_service_rule.Request,
  allow_ms allow_ms: Int,
  gate gate: Name(service.Call(gate_rule.Message, gate_rule.Answer)),
) -> #(step.Outcome(asking_service_rule.Answer), Int, process.Subject(Pid)) {
  let workers = process.new_subject()
  let setup =
    service_ask_support.setup(
      directory: service_ask_support.directory(
        gate:,
        peer: None,
        calls: process.new_subject(),
        workers:,
      ),
      observed: process.new_subject(),
    )
  let service = service_ask_support.start(setup:)
  let before = ask_support.monotonic_ms()
  let replies =
    service_ask_support.call(service:, message: Ask(request, allow_ms))
  let assert Outcomed(ask: 1, outcome:) =
    service_ask_support.reply(from: replies)
    as "the rule replied with the outcome of its ask"
  #(outcome, ask_support.monotonic_ms() - before, workers)
}

pub fn a_service_ask_ends_without_an_answer_as_each_of_its_outcomes_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  // Row: no process at the address gives NotRunning at once.
  let nobody = process.new_name("nobody")
  let #(outcome, took, _) =
    one_ask(request: OfGate(gate_rule.Echo(1)), allow_ms: patient, gate: nobody)
  assert outcome == NotRunning as "no process holds the name"
  assert took < 5000 as "at once, not at the deadline"
  // Row: a lookup with no reply gives NoAnswerInTime at once.
  let #(outcome, took, _) =
    one_ask(request: LookupGotNoReply, allow_ms: patient, gate:)
  assert outcome == NoAnswerInTime as "the lookup got no reply"
  assert took < 5000 as "at once, though the deadline is far"
  // Row: a target that never answers gives NoAnswerInTime, not before the deadline.
  let #(outcome, took, _) =
    one_ask(request: OfGate(gate_rule.Ignore), allow_ms: short, gate:)
  assert outcome == NoAnswerInTime as "the gate took the ask and never answered"
  assert took >= short as "not before the deadline"
  // Row: a worker is ended at the deadline.
  let #(outcome, _took, workers) =
    one_ask(request: ToAWorkerThatNeverAnswers, allow_ms: short, gate:)
  assert outcome == NoAnswerInTime as "the worker never answered"
  let worker =
    open_wait.received(from: workers, what: "the worker the ask started")
  event_wait.until("the worker is ended at the deadline", fn() {
    !process.is_alive(worker)
  })
  // Row: a target that ends first gives EndedBeforeAnswer.
  let #(outcome, _took, _) =
    one_ask(request: OfGate(gate_rule.Crash), allow_ms: patient, gate:)
  assert outcome == EndedBeforeAnswer as "the gate crashed on the ask"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn an_answer_after_a_service_asks_deadline_gives_the_rule_no_input_and_is_never_taken_for_a_newer_asks_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let observed = process.new_subject()
  let setup =
    service_ask_support.setup(
      directory: service_ask_support.directory(
        gate:,
        peer: None,
        calls: process.new_subject(),
        workers: process.new_subject(),
      ),
      observed:,
    )
  let service = service_ask_support.start(setup:)
  let service_pid = pid_of(service)
  let assert Ok(gate_pid) = process.named(gate) as "the gate runs"
  let first =
    service_ask_support.call(
      service:,
      message: Ask(OfGate(gate_rule.Await(1)), short),
    )
  assert service_ask_support.reply(from: first)
    == Outcomed(ask: 1, outcome: NoAnswerInTime)
    as "ask 1 timed out"
  event_wait.until(
    "the shell keeps its monitor of the gate until the late answer or the gate's end",
    fn() { list.contains(mailbox_support.monitored(service_pid), gate_pid) },
  )
  // Opening key 1 makes the gate answer ask 1, which is over, and then ask 2, in that
  // order: the older answer is in the mailbox first.
  let second =
    service_ask_support.call(
      service:,
      message: Ask(OfGate(gate_rule.Open(1)), patient),
    )
  assert service_ask_support.reply(from: second)
    == Outcomed(ask: 2, outcome: Answer(FromGate(gate_rule.Echoed(1))))
    as "ask 2 got the gate's answer to ask 2, not the late answer to ask 1"
  event_wait.until(
    "the late answer is dropped with the monitor kept for it",
    fn() { !list.contains(mailbox_support.monitored(service_pid), gate_pid) },
  )
  let outcomes =
    already_there.drained(
      observed,
      because: "the shell sends the observe before the step's effects, and the poll saw the monitor gone, an effect of that step",
    )
    |> list.filter(fn(taken: Observed) {
      case taken.0 {
        OwnEvent(ServiceAnswered(..)) -> True
        _ -> False
      }
    })
  assert list.length(outcomes) == 2
    as "the rule took the outcome of each ask once: the late answer gave it no input"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn a_service_ask_deadline_is_counted_from_the_nodes_time_when_the_services_clock_is_driven_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let deadlines = process.new_subject()
  let inner =
    service_ask_support.directory(
      gate:,
      peer: None,
      calls: process.new_subject(),
      workers: process.new_subject(),
    )
  let time = driven_time.new()
  let setup =
    service_ask_support.setup(
      directory: fn(request, due, reply) {
        process.send(deadlines, deadline.ends_at_ms(due))
        inner(request, due, reply)
      },
      observed: process.new_subject(),
    )
  let service =
    service_ask_support.start(setup: service_ask_support.driven(setup:, time:))
  let before = ask_support.monotonic_ms()
  let replies =
    service_ask_support.call(
      service:,
      message: Ask(OfGate(gate_rule.Ignore), short),
    )
  let given = open_wait.received(from: deadlines, what: "the ask's deadline")
  assert service_ask_support.reply(from: replies)
    == Outcomed(ask: 1, outcome: NoAnswerInTime)
    as "the ask ended at its deadline though the driven clock never moved"
  let after = ask_support.monotonic_ms()
  assert after - before >= short as "not before the node's time had passed it"
  assert given >= before + short && given <= after
    as "the directory is given the node's time plus the time allowed, not the driven clock's"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn a_service_ask_deadline_counts_from_the_time_the_step_took_its_input_not_from_when_its_effects_were_carried_out_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let deadlines = process.new_subject()
  let inner =
    service_ask_support.directory(
      gate:,
      peer: None,
      calls: process.new_subject(),
      workers: process.new_subject(),
    )
  let base = ask_support.monotonic_ms()
  let clock = service_ask_support.new_clock(base)
  let setup =
    service_ask_support.setup(
      directory: fn(request, due, reply) {
        process.send(deadlines, deadline.ends_at_ms(due))
        inner(request, due, reply)
      },
      observed: process.new_subject(),
    )
  let setup = service_ask_support.on_the_set_clock(setup:, clock:)
  // The step's effect, the send to Sessions, takes a long time on the node's clock, as a
  // creature's start can: the clock reads 5 s later when it returns.
  let setup =
    service_ask_support.Setup(
      ..setup,
      reach: service.Reach(..setup.reach, send: fn(_to, _message) {
        service_ask_support.set_clock(clock, base + 5000)
        Ok(Nil)
      }),
    )
  let service = service_ask_support.start(setup:)
  let replies =
    service_ask_support.call(
      service:,
      message: Ask(OfGate(gate_rule.Echo(1)), short),
    )
  assert open_wait.received(from: deadlines, what: "the ask's deadline")
    == base + short
    as "the time allowed is counted from the node's time when the step took its input, not from when its effects had been carried out"
  let _outcome = service_ask_support.reply(from: replies)
  let _reason = ask_support.stop_tree(tree)
  Nil
}

/// One row of what reaches a service during its ask.
type During {
  During(
    what: String,
    /// Run before the ask, with the service and the process its watch finds.
    before: fn(
      process.Subject(
        service.Call(asking_service_rule.Message, asking_service_rule.Outgoing),
      ),
      Pid,
      driven_time.Time,
    ) -> Nil,
    ask: asking_service_rule.Message,
    /// Run while the ask is out.
    during: fn(
      process.Subject(
        service.Call(asking_service_rule.Message, asking_service_rule.Outgoing),
      ),
      Pid,
      driven_time.Time,
    ) -> Nil,
    /// Whether the row's input waits in the mailbox during the ask.
    waits_in_the_mailbox: Bool,
    /// The input that ends the row's wait for what it took.
    matches: Matcher,
    /// An input the rule must take before the one that `matches`, after the
    /// outcome: the row's arrival order.
    taken_first: Option(Matcher),
  )
}

type Matcher =
  fn(
    step.Event(
      step.ServiceEvent(asking_service_rule.Message, asking_service_rule.Answer),
    ),
  ) -> Bool

fn nothing(
  _service: process.Subject(
    service.Call(asking_service_rule.Message, asking_service_rule.Outgoing),
  ),
  _target: Pid,
  _time: driven_time.Time,
) -> Nil {
  Nil
}

/// The ask every row but the creature's makes: a gate key nobody opens until the
/// test does.
fn waiting_for_key_one() -> asking_service_rule.Message {
  Ask(OfGate(gate_rule.Await(1)), patient)
}

fn is_answered(entry: Observed) -> Bool {
  case entry.0 {
    OwnEvent(ServiceAnswered(..)) -> True
    _ -> False
  }
}

pub fn what_reaches_a_service_during_an_ask_is_taken_after_its_outcome_in_arrival_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let call = fn(message) {
    fn(service, _target, _time) {
      let _replies = service_ask_support.call(service:, message:)
      Nil
    }
  }
  let tell = fn(message) {
    fn(service, _target, _time) {
      let assert Ok(_sent) = service.tell_subject(service, message)
        as "the tell reached the service"
      Nil
    }
  }
  let rows = [
    During(
      what: "a call",
      before: nothing,
      ask: waiting_for_key_one(),
      during: call(Echo(5)),
      waits_in_the_mailbox: True,
      taken_first: None,
      matches: fn(event) {
        case event {
          OwnEvent(Asked(message: Echo(5), ..)) -> True
          _ -> False
        }
      },
    ),
    During(
      what: "a tell",
      before: nothing,
      ask: waiting_for_key_one(),
      during: tell(Note(6)),
      waits_in_the_mailbox: True,
      taken_first: None,
      matches: fn(event) {
        case event {
          OwnEvent(Told(message: Note(6))) -> True
          _ -> False
        }
      },
    ),
    During(
      what: "a call and then a tell, in the order they came",
      before: nothing,
      ask: waiting_for_key_one(),
      during: fn(service, target, time) {
        call(Echo(7))(service, target, time)
        tell(Note(8))(service, target, time)
      },
      waits_in_the_mailbox: True,
      taken_first: Some(fn(event) {
        case event {
          OwnEvent(Asked(message: Echo(7), ..)) -> True
          _ -> False
        }
      }),
      matches: fn(event) {
        case event {
          OwnEvent(Told(message: Note(8))) -> True
          _ -> False
        }
      },
    ),
    During(
      what: "a timer's firing",
      before: fn(service, _target, _time) {
        let replies =
          service_ask_support.call(
            service:,
            message: StartTimer(timer: 1, after_ms: 100),
          )
        let _reply = service_ask_support.reply(from: replies)
        Nil
      },
      ask: waiting_for_key_one(),
      during: fn(service, _target, time) {
        driven_time.advance_while_a_participant_waits(
          time:,
          held: pid_of(service),
          ms: 100,
        )
      },
      waits_in_the_mailbox: True,
      taken_first: None,
      matches: fn(event) {
        case event {
          OwnEvent(ServiceTimerFired(timer: step.TimerId(1))) -> True
          _ -> False
        }
      },
    ),
    During(
      what: "the end of a watched process",
      before: fn(service, _target, _time) {
        let replies =
          service_ask_support.call(
            service:,
            message: WatchAt(watch: 7, target: service_ask_support.nowhere()),
          )
        let _reply = service_ask_support.reply(from: replies)
        Nil
      },
      ask: waiting_for_key_one(),
      during: fn(_service, target, _time) { process.kill(target) },
      waits_in_the_mailbox: True,
      taken_first: None,
      matches: fn(event) {
        event == WatchEnded(watch: WatchId(7), end: step.Crashed)
      },
    ),
    During(
      what: "a creature that did not start",
      before: nothing,
      ask: AskAfterStartingCreature(
        watch: 3,
        creature: service_shell_creature_test.a_creature(),
        request: OfGate(gate_rule.Await(1)),
        allow_ms: patient,
      ),
      during: nothing,
      waits_in_the_mailbox: False,
      taken_first: None,
      matches: fn(event) {
        case event {
          OwnEvent(CreatureNotStarted(watch: WatchId(3), ..)) -> True
          _ -> False
        }
      },
    ),
  ]
  list.each(rows, fn(row) {
    let #(gate, tree) = started_gate()
    let target = process.spawn_unlinked(process.sleep_forever)
    let observed = process.new_subject()
    let setup =
      service_ask_support.setup(
        directory: service_ask_support.directory(
          gate:,
          peer: None,
          calls: process.new_subject(),
          workers: process.new_subject(),
        ),
        observed:,
      )
    let time = driven_time.new()
    let setup =
      service_ask_support.Setup(
        ..setup,
        time: driven_time.service_time(time),
        reach: service.Reach(
          ..service.watch_only(locate: fn(_address) { Ok(target) }),
          start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
        ),
      )
    let service = service_ask_support.start(setup:)
    let pid = pid_of(service)
    let assert Ok(gate_pid) = process.named(gate) as "the gate runs"
    row.before(service, target, time)
    let asking = service_ask_support.call(service:, message: row.ask)
    event_wait.until("the service waits for its ask's answer", fn() {
      list.contains(mailbox_support.monitored(pid), gate_pid)
    })
    row.during(service, target, time)
    case row.waits_in_the_mailbox {
      True ->
        event_wait.until(row.what <> " waits in the mailbox", fn() {
          mailbox_support.queued(pid) >= 1
        })
      False -> Nil
    }
    assert ask_support.open_key(gate, 1) == 1
    let _outcome = service_ask_support.reply(from: asking)
    let taken = taken_until(observed, row.matches)
    assert list.any(list.take(taken, list.length(taken) - 1), is_answered)
      as { row.what <> " is taken after the outcome, not during the ask" }
    case row.taken_first {
      Some(_) -> assert_arrival_order(row:, taken:)
      None -> Nil
    }
    let _reason = ask_support.stop_tree(tree)
    Nil
  })
}

/// A row with a `taken_first` input: it is among the inputs taken, before the one
/// that `matches`.
fn assert_arrival_order(row row: During, taken taken: List(Observed)) -> Nil {
  let assert Some(first) = row.taken_first
    as { row.what <> ": a row with no input to come first" }
  let positions = list.index_map(taken, fn(entry, index) { #(index, entry.0) })
  let assert Ok(#(first_at, _)) =
    list.find(positions, fn(entry) { first(entry.1) })
    as { row.what <> ": the input that comes first was taken" }
  let assert Ok(#(last_at, _)) =
    list.find(positions, fn(entry) { { row.matches }(entry.1) })
  assert first_at < last_at
    as { row.what <> ": the inputs were taken in the order they came" }
}

/// The inputs the rule took, up to and with the first that `matches`.
fn taken_until(
  observed: process.Subject(Observed),
  matches: fn(
    step.Event(
      step.ServiceEvent(asking_service_rule.Message, asking_service_rule.Answer),
    ),
  ) -> Bool,
) -> List(Observed) {
  let taken = service_ask_support.took(from: observed)
  case matches(taken.0) {
    True -> [taken]
    False -> [taken, ..taken_until(observed, matches)]
  }
}

pub fn a_call_made_to_a_service_during_its_ask_is_answered_after_the_ask_and_a_late_reply_is_dropped_by_the_caller_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, gate_tree) = started_gate()
  let second_service = process.new_name("second_service")
  let first_service = process.new_name("first_service")
  let b_observed = process.new_subject()
  let a_observed = process.new_subject()
  let directory = fn(peer) {
    service_ask_support.directory(
      gate:,
      peer:,
      calls: process.new_subject(),
      workers: process.new_subject(),
    )
  }
  let b_tree =
    ask_support.start_tree(service_ask_support.supervised(
      name: second_service,
      setup: service_ask_support.setup(
        directory: directory(None),
        observed: b_observed,
      ),
    ))
  let a_tree =
    ask_support.start_tree(service_ask_support.supervised(
      name: first_service,
      setup: service_ask_support.setup(
        directory: directory(Some(second_service)),
        observed: a_observed,
      ),
    ))
  let assert Ok(b_pid) = process.named(second_service) as "B runs"
  let assert Ok(a_pid) = process.named(first_service) as "A runs"
  // B waits for key 1 with no deadline in reach; A asks B for an echo, allowing 300
  // ms. The test opens the key after A's outcome, so no time decides either outcome.
  let b_asking =
    service_ask_support.call_named(
      name: second_service,
      message: Ask(OfGate(gate_rule.Await(1)), patient),
    )
  event_wait.until("B waits for its ask", fn() {
    mailbox_support.monitored(b_pid) != []
  })
  let a_asking =
    service_ask_support.call_named(
      name: first_service,
      message: Ask(OfPeer(Echo(9)), short),
    )
  assert service_ask_support.reply(from: a_asking)
    == Outcomed(ask: 1, outcome: NoAnswerInTime)
    as "A's call waited in B's mailbox past A's deadline"
  assert ask_support.open_key(gate, 1) == 1 as "B's ask was waiting for key 1"
  assert service_ask_support.reply(from: b_asking)
    == Outcomed(ask: 1, outcome: Answer(FromGate(gate_rule.Opened(1))))
    as "B's own ask got its answer once the key opened"
  // B's reply to A's call is sent in the step that takes the call; once B and then
  // A have taken what they were sent, A has taken that reply, so a read of A's
  // monitors needs no wait and a late reply A kept fails the assertion.
  let _b = mailbox_support.settled(b_pid)
  assert mailbox_support.monitored(mailbox_support.settled(a_pid)) == []
    as "A dropped B's late reply with its monitor"
  let assert [
    #(OwnEvent(Started), _),
    #(OwnEvent(Asked(caller: CallerId(1), ..)), _),
    #(
      OwnEvent(ServiceAnswered(
        outcome: Answer(FromGate(gate_rule.Opened(1))),
        ..,
      )),
      _,
    ),
    #(OwnEvent(Asked(caller: CallerId(2), message: Echo(9))), _),
  ] =
    already_there.drained(
      b_observed,
      because: "settled(b_pid) shows B took what it was sent, and B sent every observe in its steps",
    )
    as "B took A's call after its own ask ended"
  let assert [
    #(OwnEvent(Started), _),
    #(OwnEvent(Asked(..)), _),
    #(OwnEvent(ServiceAnswered(outcome: NoAnswerInTime, ..)), _),
  ] =
    already_there.drained(
      a_observed,
      because: "settled(a_pid) shows A took what it was sent, and A sent every observe in its steps",
    )
    as "A took nothing for B's late reply"
  let _reason = ask_support.stop_tree(a_tree)
  let _reason = ask_support.stop_tree(b_tree)
  let _reason = ask_support.stop_tree(gate_tree)
  Nil
}

pub fn two_services_asking_each_other_the_one_with_the_earlier_deadline_gets_no_answer_in_time_and_the_other_gets_its_answer_and_both_go_on_test() -> Nil {
  use <- owned_test.run(10_000)
  let first_service = process.new_name("first_service")
  let second_service = process.new_name("second_service")
  let a_observed = process.new_subject()
  let b_observed = process.new_subject()
  let #(gate, gate_tree) = started_gate()
  let directory = fn(peer) {
    service_ask_support.directory(
      gate:,
      peer:,
      calls: process.new_subject(),
      workers: process.new_subject(),
    )
  }
  let a_tree =
    ask_support.start_tree(service_ask_support.supervised(
      name: first_service,
      setup: service_ask_support.setup(
        directory: directory(Some(second_service)),
        observed: a_observed,
      ),
    ))
  let b_tree =
    ask_support.start_tree(service_ask_support.supervised(
      name: second_service,
      setup: service_ask_support.setup(
        directory: directory(Some(first_service)),
        observed: b_observed,
      ),
    ))
  let assert Ok(a_pid) = process.named(first_service) as "A runs"
  let assert Ok(b_pid) = process.named(second_service) as "B runs"
  // A asks B and allows 50 ms; B, in the step that takes A's call, asks A and
  // allows 5 s. A's deadline comes first: A gives up and goes on, takes B's call
  // from its mailbox and answers it, and B gets A's answer.
  let asking =
    service_ask_support.call_named(
      name: first_service,
      message: Ask(OfPeer(Ask(OfPeer(Echo(1)), 5000)), 50),
    )
  assert service_ask_support.reply(from: asking)
    == Outcomed(ask: 1, outcome: NoAnswerInTime)
    as "A's ask, the earlier deadline, got no answer in time"
  let assert [
    #(OwnEvent(Started), _),
    #(OwnEvent(Asked(caller: CallerId(1), ..)), _),
    #(OwnEvent(ServiceAnswered(outcome: Answer(FromPeer(Plain(1))), ..)), _),
  ] = list.take(drain_when(b_observed, count: 3), 3)
    as "B's ask got A's answer: the later deadline's ask gets its answer"
  // B's reply to A's call is sent in the step that takes the call; once B and then
  // A have taken what they were sent, A has taken that reply, so a read of A's
  // monitors needs no wait and a late reply A kept fails the assertion.
  let _b = mailbox_support.settled(b_pid)
  assert mailbox_support.monitored(mailbox_support.settled(a_pid)) == []
    as "A dropped B's reply to A's call with its monitor"
  let echoed_by_a =
    service_ask_support.call_named(name: first_service, message: Echo(2))
  assert service_ask_support.reply(from: echoed_by_a) == Plain(2) as "A goes on"
  let echoed_by_b =
    service_ask_support.call_named(name: second_service, message: Echo(3))
  assert service_ask_support.reply(from: echoed_by_b) == Plain(3) as "B goes on"
  let _reason = ask_support.stop_tree(a_tree)
  let _reason = ask_support.stop_tree(b_tree)
  let _reason = ask_support.stop_tree(gate_tree)
  Nil
}

/// The first `count` inputs the rule took, waited for.
fn drain_when(
  observed: process.Subject(Observed),
  count count: Int,
) -> List(Observed) {
  case count {
    0 -> []
    _ -> {
      let taken = service_ask_support.took(from: observed)
      [taken, ..drain_when(observed, count: count - 1)]
    }
  }
}

pub fn a_stop_during_a_service_ask_ends_the_wait_and_stopping_follows_the_step_with_its_deadline_from_the_stops_arrival_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let observed = process.new_subject()
  let setup =
    service_ask_support.setup(
      directory: service_ask_support.directory(
        gate:,
        peer: None,
        calls: process.new_subject(),
        workers: process.new_subject(),
      ),
      observed:,
    )
  let time = driven_time.new()
  let setup =
    service_ask_support.Setup(..setup, time: driven_time.service_time(time))
  let service = service_ask_support.start(setup:)
  let pid = pid_of(service)
  let ended = process.monitor(pid)
  let _asking =
    service_ask_support.call(
      service:,
      message: Ask(OfGate(gate_rule.Await(1)), patient),
    )
  event_wait.until("the service waits for its ask's answer", fn() {
    mailbox_support.monitored(pid) != []
  })
  // The driven clock moves on while the service waits: the stop's deadline counts from
  // the clock as it is when the stop arrives, not as it was when the ask began.
  let at_the_ask = driven_time.now(time:).monotonic_ms
  driven_time.advance_while_a_participant_waits(time:, held: pid, ms: 5000)
  process.send_abnormal_exit(pid, runtime.Shutdown)
  let assert [
    #(OwnEvent(Started), _),
    #(OwnEvent(Asked(..)), _),
    #(OwnEvent(ServiceAnswered(ask: AskId(1), outcome: StoppedWaiting)), _),
    #(Stopping(deadline_ms:), stopped),
  ] = drain_when(observed, count: 4)
    as "the stop ended the wait, and Stopping is the input after the outcome"
  assert deadline_ms == driven_time.now(time:).monotonic_ms + 1000
    && deadline_ms - 1000 == at_the_ask + 5000
    as "the deadline counts from the stop's arrival: the clock's reading after it moved on, not the ask's"
  assert stopped == step.Effects([step.Stop]) as "and the rule stopped"
  let _reason =
    ask_support.ended(watched: ended, what: "the service to end after its stop")
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn the_service_shell_still_ends_its_wait_at_the_exit_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let observed = process.new_subject()
  let workers = process.new_subject()
  let time = driven_time.new()
  let setup =
    service_ask_support.setup(
      directory: service_ask_support.directory(
        gate:,
        peer: None,
        calls: process.new_subject(),
        workers:,
      ),
      observed:,
    )
  let service =
    service_ask_support.start(setup: service_ask_support.driven(setup:, time:))
  let pid = pid_of(service)
  let ended = process.monitor(pid)
  let _asking =
    service_ask_support.call(
      service:,
      message: Ask(ToAWorkerThatNeverAnswers, patient),
    )
  let worker =
    open_wait.received(from: workers, what: "the worker the ask started")
  event_wait.until("the service waits for its worker's answer", fn() {
    mailbox_support.monitored(pid) != []
  })
  let sent_ms = ask_support.monotonic_ms()
  process.send_abnormal_exit(pid, runtime.Shutdown)
  // The service's wait on a worker is not the connection's: it ends at the exit,
  // since the service keeps its own shutdown time, which the stop's deadline
  // counts. A wait that went on past the exit would give the outcome the worker's
  // silence gives, `NoAnswerInTime`, a shutdown time later.
  let assert [
    #(OwnEvent(Started), _),
    #(OwnEvent(Asked(..)), _),
    #(OwnEvent(ServiceAnswered(ask: AskId(1), outcome: StoppedWaiting)), _),
    #(Stopping(deadline_ms:), stopped),
  ] = drain_when(observed, count: 4)
    as "the exit ended the wait on the worker, and Stopping is the input after the outcome"
  assert ask_support.monotonic_ms() - sent_ms < short
    as "the wait ended at the exit, not after the worker's silence"
  assert deadline_ms == driven_time.now(time:).monotonic_ms + 1000
    as "the stop's deadline is the service's shutdown time from the exit's arrival"
  assert stopped == step.Effects([step.Stop]) as "and the rule stopped"
  let _reason =
    ask_support.ended(watched: ended, what: "the service to end after its stop")
  assert process.is_alive(worker)
    as "the exit does not end the worker: a worker is ended at a deadline or a bound"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn a_step_that_ends_in_an_ask_after_a_stop_during_an_earlier_ask_gets_stopped_waiting_and_no_call_to_the_directory_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let observed = process.new_subject()
  let calls = process.new_subject()
  let setup =
    service_ask_support.setup(
      directory: service_ask_support.directory(
        gate:,
        peer: None,
        calls:,
        workers: process.new_subject(),
      ),
      observed:,
    )
  let service = service_ask_support.start(setup:)
  let pid = pid_of(service)
  let _asking =
    service_ask_support.call(
      service:,
      message: AskThen(
        first: OfGate(gate_rule.Await(1)),
        then: OfGate(gate_rule.Await(2)),
        allow_ms: patient,
      ),
    )
  event_wait.until("the service waits for its first ask", fn() {
    mailbox_support.monitored(pid) != []
  })
  process.send_abnormal_exit(pid, runtime.Shutdown)
  let assert [
    #(OwnEvent(Started), _),
    #(OwnEvent(Asked(..)), _),
    #(OwnEvent(ServiceAnswered(ask: AskId(1), outcome: StoppedWaiting)), _),
    #(OwnEvent(ServiceAnswered(ask: AskId(2), outcome: StoppedWaiting)), _),
    #(Stopping(..), _),
  ] = drain_when(observed, count: 5)
    as "the second ask got StoppedWaiting from the step that took the first, and Stopping came after"
  assert already_there.drained(
      calls,
      because: "the directory hook runs in the service shell, which sent the fifth observed event, Stopping, after it",
    )
    == [OfGate(gate_rule.Await(1))]
    as "the directory was called for the first ask only"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn a_service_that_crashes_during_its_ask_restarts_empty_and_the_answer_that_comes_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, gate_tree) = started_gate()
  let first_service = process.new_name("first_service")
  let second_service = process.new_name("second_service")
  let a_observed = process.new_subject()
  let b_observed = process.new_subject()
  let directory = fn(peer) {
    service_ask_support.directory(
      gate:,
      peer:,
      calls: process.new_subject(),
      workers: process.new_subject(),
    )
  }
  let b_tree =
    ask_support.start_tree(service_ask_support.supervised(
      name: second_service,
      setup: service_ask_support.setup(
        directory: directory(None),
        observed: b_observed,
      ),
    ))
  let a_tree =
    ask_support.start_tree(service_ask_support.supervised(
      name: first_service,
      setup: service_ask_support.setup(
        directory: directory(Some(second_service)),
        observed: a_observed,
      ),
    ))
  let assert Ok(first) = process.named(second_service) as "B runs"
  let assert Ok(gate_pid) = process.named(gate) as "the gate runs"
  let asking =
    service_ask_support.call_named(
      name: first_service,
      message: Ask(OfPeer(Ask(OfGate(gate_rule.Await(1)), patient)), patient),
    )
  event_wait.until("B waits for the gate", fn() {
    list.contains(mailbox_support.monitored(first), gate_pid)
  })
  process.kill(first)
  assert service_ask_support.reply(from: asking)
    == Outcomed(ask: 1, outcome: EndedBeforeAnswer)
    as "the caller of the service that crashed in its ask gets EndedBeforeAnswer"
  let _restarted = ask_support.await_new_pid(name: second_service, not: first)
  // Key 1 opens: the gate answers the old instance's ask, to a subject no process
  // holds now.
  assert ask_support.open_key(gate, 1) == 1
    as "the gate held the old instance's ask"
  let again =
    service_ask_support.call_named(
      name: second_service,
      message: Ask(OfGate(gate_rule.Echo(2)), patient),
    )
  assert service_ask_support.reply(from: again)
    == Outcomed(ask: 1, outcome: Answer(FromGate(gate_rule.Echoed(2))))
    as "the restarted service begins from its rule's new: its first ask is numbered 1 again, and it got its own answer, not the old one"
  let taken =
    already_there.drained(
      b_observed,
      because: "instance 2 sent the observe of its second ask before it sent the reply the test took",
    )
  let outcomes =
    list.filter(taken, fn(entry: Observed) {
      case entry.0 {
        OwnEvent(ServiceAnswered(..)) -> True
        _ -> False
      }
    })
  assert list.length(outcomes) == 1
    as "the restarted service took one outcome, its own: the old answer gave it no input"
  let _reason = ask_support.stop_tree(a_tree)
  let _reason = ask_support.stop_tree(b_tree)
  let _reason = ask_support.stop_tree(gate_tree)
  Nil
}

pub fn a_service_whose_start_step_asks_finishes_starting_before_the_ask_is_made_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(gate, tree) = started_gate()
  let observed = process.new_subject()
  let calls = process.new_subject()
  let setup =
    service_ask_support.setup(
      directory: service_ask_support.directory(
        gate:,
        peer: None,
        calls:,
        workers: process.new_subject(),
      ),
      observed:,
    )
  // The start step asks for a key that opens only after the service has started: a
  // service that made the ask inside its start-up would not return from `start`.
  let service =
    service_ask_support.start(
      setup: service_ask_support.Setup(
        ..setup,
        start_ask: Some(#(OfGate(gate_rule.Await(1)), patient)),
      ),
    )
  let assert #(OwnEvent(Started), step.EffectsThenAsk(..)) =
    service_ask_support.took(from: observed)
    as "the start step ended in an ask"
  assert open_wait.received(from: calls, what: "the ask's request")
    == OfGate(gate_rule.Await(1))
    as "the ask was made after the start returned"
  // The service reports the ask before it sends it, and monitors the gate once it has sent it.
  let assert Ok(gate_pid) = process.named(gate) as "the gate runs"
  event_wait.until("the service waits for the gate", fn() {
    list.contains(mailbox_support.monitored(pid_of(service)), gate_pid)
  })
  assert ask_support.open_key(gate, 1) == 1
    as "the gate held the ask the started service made"
  let assert #(
    OwnEvent(ServiceAnswered(
      ask: AskId(1),
      outcome: Answer(FromGate(gate_rule.Opened(1))),
    )),
    _,
  ) = service_ask_support.took(from: observed)
    as "the outcome is the first input after Started"
  let _reason = ask_support.stop_tree(tree)
  Nil
}
