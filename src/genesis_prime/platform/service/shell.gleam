//// The shell of a service: a gleam_otp actor under a supervisor, running one
//// rule with no socket: it turns everything that reaches the process into the
//// rule's inputs, carries out the rule's effects in order and decides nothing.
//// A named service registers its name; an unnamed one's subject is held by its
//// starter (maps: genesis_prime/map/registry). Its `Call` is in genesis_prime/platform/service/service,
//// its ask path in genesis_prime/platform/step/asking; connection shell: genesis_prime/platform/socket/shell.
////
//// One service, from start to end:
////
//// ```
//// supervisor starts it ─▶ the actor registers its name (a named one), joins
////                          its address (one found at an address), traps exits
////   OwnEvent(Started)                               ─▶ step ─▶ effects
////   after each step's effects, before the mailbox is read:
////     a creature not started ─▶ OwnEvent(CreatureNotStarted(id, reason)) ─▶ step ─▶ effects
////     a watch of a target no process holds ─▶ WatchEnded(id) ─▶ step ─▶ effects
////   loop:
////     Call(message, reply)  ─▶ OwnEvent(Asked(CallerId(n), message)) ─▶ step ─▶ effects
////     TellCall(message)     ─▶ OwnEvent(Told(message))                 ─▶ step ─▶ effects
////     a timer's firing      ─▶ OwnEvent(ServiceTimerFired(id))        ─▶ step ─▶ effects
////     a watched process's DOWN ─▶ WatchEnded(id)           ─▶ step ─▶ effects
////     the parent's exit     ─▶ Stopping(now + shutdown_ms) ─▶ step ─▶ effects
////   Reply(CallerId(n), answer) ─▶ that call's reply(answer); the caller is forgotten
//// ```
////
//// - **CallerId.** Calls are numbered from 1 as they arrive, so a recording names each caller.
//// - **A tell** has no caller and no reply: a connection's `Tell` effect sent as `TellCall`.
//// - **A late reply** the asker's shell drops with no rule input; the service never knows.
//// - **A crash** restarts the service from `new`: askers get `EndedBeforeAnswer` or `NotRunning`.
//// - **Stopping** gives the rule now + `shutdown_ms` to stop; past the deadline it is killed.
//// - **A stray message** is dropped and logged by its kind, never contents (a possible secret).
//// - **Stop** runs the other effects, then exits `shutdown`; `normal` is a supervisor failure.
//// - **Send**, **Register**, **Unregister** go through the settings' `reach`; none there drops it.
//// - **Watch** monitors what `locate` finds, ending once as `WatchEnded(id)`; repeated ids crash;
////   **Unwatch** drops the monitor and flushes its DOWN, and does nothing for an id not open.
//// - **A restart** drops the process's watches and timers; a rule opens what it needs again.
//// - **StartCreature** has `reach` start it and watches it; failure is `CreatureNotStarted`.
//// - **StartUnit** is the same for a unit, watched as `Unit(address)`, but it ends its step: the
////   outcome, `UnitStarted` or `UnitNotStarted`, is the next input, and the rule publishes the unit
////   only in the step that takes `UnitStarted`. An effect after it in its step ends the process.
//// - **A `TellStamped`** is a tell from a shell of the same player: the input's time is what
////   the player's script gives for the stamp, as a connection shell's `caused` does
////   (genesis_prime/platform/socket/script).
//// - **The clock is told the kind of each input** (`input_kind`), and the player's hooks are
////   called: `dispatched` before a send to a `Connection`, `finished` when a step's effects
////   are done; a server's do nothing and a replay counts the work with them.
//// - **A timer** fires once as `ServiceTimerFired(id)` on `Settings.time`; repeated ids crash.
//// - **`CancelServiceTimer`** cancels it: no firing follows, and a stale firing is dropped.
//// - **An ask** (`EffectsThenAsk`): `directory`, wait, `ServiceAnswered`; at start, on `Begin`.

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/group_registry.{type Scope}
import genesis_prime/platform/recording/wire_recording
import genesis_prime/platform/service/service.{
  type Call, type Reach, type Sent, Call, TellCall, TellStamped,
}
import genesis_prime/platform/socket/script.{
  type Caused, type Clock, type Elapsed, type NodeClock, type Scheduler,
  type Script,
}
import genesis_prime/platform/step/asking.{type Kept}
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/runtime.{Shutdown}
import genesis_prime/platform/step/step.{
  type Address, type Ask, type CreatureStart, type Effect, type Event,
  type Outcome, type ServiceEffect, type ServiceEvent, type ServiceRule,
  type TimerId, type WatchId, Asked, CallerId, CancelServiceTimer,
  CreatureNotStarted, Effects, EffectsThenAsk, Input, LogError, OwnEffect,
  OwnEvent, Reply, Send, ServiceAnswered, ServiceTimerFired, StartCreature,
  StartServiceTimer, StartUnit, Started, StoppedWaiting, Stopping, Told,
  UnitNotStarted, UnitStarted, WatchEnded,
}
import genesis_prime/platform/step/timer as timer_book
import genesis_prime/platform/step/watch.{type Watches}
import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result

/// The clock a service's inputs take their `Now` from, the node's own time for
/// an input (what an ask's wait counts its deadline from: `NodeClock`, as a
/// connection's script has) and the scheduler its timers start on. A server's is
/// `real_time()`; a whole-server test gives the service the driven clock's
/// (`driven_time.service_time`), so a timer fires only when the test advances the
/// clock, while an ask's deadline still counts on the node's clock.
pub type ServiceTime {
  ServiceTime(
    clock: Clock,
    node_monotonic_ms: NodeClock,
    schedule: Scheduler,
    caused: Caused,
    dispatched: fn() -> Nil,
    finished: fn() -> Nil,
  )
}

/// The node's own clock and the operating system's timer.
pub fn real_time() -> ServiceTime {
  ServiceTime(
    clock: fn(_taking) { runtime.now() },
    node_monotonic_ms: fn(now) { now.monotonic_ms },
    schedule: script.operating_system_timer,
    caused: fn(_stamp) { runtime.now() },
    dispatched: nothing,
    finished: nothing,
  )
}

/// The kind of input an event is, as the clock is told it (`script.Clock`): a service's first
/// input is the process's own start (`Accepted`), a message to it or the outcome of a start it
/// asked for comes from another process (`Woken`), and the rest are the kinds of their names.
pub fn input_kind(
  event event: Event(ServiceEvent(message, answer)),
) -> wire_recording.Input {
  case event {
    OwnEvent(Started) -> wire_recording.Accepted
    OwnEvent(Asked(..))
    | OwnEvent(Told(..))
    | OwnEvent(CreatureNotStarted(..))
    | OwnEvent(UnitStarted(..))
    | OwnEvent(UnitNotStarted(..)) -> wire_recording.Woken
    OwnEvent(ServiceTimerFired(timer: step.TimerId(number))) ->
      wire_recording.TimerFired(timer: number)
    OwnEvent(ServiceAnswered(outcome:, ..)) ->
      wire_recording.Answered(outcome: wire_recording.outcome_taken(outcome:))
    WatchEnded(..) -> wire_recording.WatchEnded
    Stopping(..) -> wire_recording.Stopping
  }
}

/// The clock's reading for the input `event` is.
fn clocked(
  running running: Running(settings, state, request, message, answer, outgoing),
  event event: Event(ServiceEvent(message, answer)),
) -> step.Now {
  running.settings.time.clock(input_kind(event:))
}

fn nothing() -> Nil {
  Nil
}

/// The time of a shell that takes its player's script: its clock, its node time, its timers
/// and the hooks the replay counts its work with, as the script gives them. The unit's shell
/// is given the script of its player's connection this way (`script.Players`).
pub fn script_time(script script: Script) -> ServiceTime {
  ServiceTime(
    clock: script.clock,
    node_monotonic_ms: script.node_monotonic_ms,
    schedule: script.schedule,
    caused: script.caused,
    dispatched: script.dispatched,
    finished: script.finished,
  )
}

/// What a service is started with.
pub type Settings(settings, state, request, message, answer, outgoing) {
  Settings(
    /// The rule. `outgoing` is what it answers and sends with; a rule that makes
    /// no ask has the request type `NoAsk` and the answer type `NoAnswer`.
    rule: ServiceRule(settings, state, request, message, answer, outgoing),
    /// How it finds the processes its rule watches and sends to.
    reach: Reach(outgoing),
    /// How the shell reaches the process a request names, as a connection's
    /// (genesis_prime/platform/socket/shell `Settings.directory`): it sends the
    /// request with `reply` and says where it went, or `Error(Nil)` when that
    /// process is not running. Made once at start from the services' names; a
    /// rule never sees it. A service that makes no ask has `service.no_asks`.
    directory: fn(request, Deadline, fn(answer) -> Nil) -> Result(Sent, Nil),
    /// How long it has to stop once the supervisor stops it; the child's
    /// shutdown timeout.
    shutdown_ms: Int,
    /// The scope it is told through, with the address it is found at when it joins
    /// one, or `None` for a service told only by its subject.
    found_at: Option(Reached(message, outgoing)),
    /// Where it reads the time of each input and starts its timers.
    time: ServiceTime,
  )
}

/// How a service is told through a scope of genesis_prime/platform/group_registry. Either way
/// its selector takes what `deliver_*` and `deliver_to` send it.
pub type Reached(message, outgoing) {
  /// Found by an address: the shell joins the address before its rule's first
  /// step, so any process that has what the service sends can find it.
  FoundAt(scope: Scope(Call(message, outgoing)), address: Address)
  /// Joins no address: a process that holds the service's pid (a creature holds its
  /// map's run) tells it with `group_registry.deliver_to`, and the scope fixes the
  /// type of what it is told.
  ToldThrough(scope: Scope(Call(message, outgoing)))
}

/// What reaches the actor: a call, an exit signal it traps, a timer's firing,
/// the end of a process it watches, or a message it does not take.
type Mail(message, answer, outgoing) {
  /// A call sent through the service's subject, or a tell sent through its
  /// scope (`group_registry.deliver_one`).
  Called(call: Call(message, outgoing))
  /// A timer fired: its id and the reference of the start it came from
  /// (`script.Elapsed`).
  TimerElapsed(timer: TimerId, reference: Reference)
  Exited(exit: process.ExitMessage)
  /// The end of a process the rule watches, by its monitor, or of the target of a
  /// kept ask.
  Ended(down: process.Down)
  /// An ask's answer, tagged with the ask's reference, whether the shell still
  /// waits for it or not: one that arrives outside a wait is late.
  AnswerArrived(tag: Reference, answer: answer)
  /// The first message: the actor sends it to itself as it starts, before it registers
  /// its name, so an ask the `Started` step ended in is made after start-up has returned.
  Begin
  /// A message no other selector takes.
  Stray(message: Dynamic)
}

/// A running service: its settings, its parent, the rule's state, the calls
/// not yet answered by the number the shell gave each, the monitor of each
/// watch the rule has open, the timers it has running with the subject their
/// firings arrive on, the creatures that did not start in the step being
/// carried out, each with the watch it was to be under, in the order named, the
/// subject its asks are answered on (new at each start, so a restarted service
/// never takes an old instance's answer), the asks kept without an answer and
/// the stop deadline of a stop that arrived during an ask.
type Running(settings, state, request, message, answer, outgoing) {
  Running(
    settings: Settings(settings, state, request, message, answer, outgoing),
    parent: Pid,
    state: state,
    callers: Dict(Int, fn(outgoing) -> Nil),
    next_caller: Int,
    watches: Watches(Nil),
    timers: timer_book.Timers,
    elapsed: Subject(Elapsed),
    unstarted: List(Unstarted),
    answers: Subject(#(Reference, answer)),
    kept: Kept,
    stopping: Option(Int),
    /// Whether the `Started` step is being taken, in the actor's start-up: an ask it
    /// ends in is kept in `deferred` for `Begin`, never made there. A flag beside
    /// `deferred`, because `deferred` is set only by a step that ended in an ask and
    /// a step that did not must be told apart from one taken after start-up.
    starting: Bool,
    deferred: Option(Deferred(request)),
  )
}

/// What a creature or a unit a step named came to, kept to be given to the rule once the
/// step's effects are carried out: a creature that did not start, and a unit's outcome.
type Unstarted {
  CreatureUnstarted(watch: WatchId, reason: String)
  UnitUnstarted(watch: WatchId, reason: String)
  UnitRunning(watch: WatchId)
}

/// The ask the `Started` step ended in, with the node's time for that input and the
/// input's own time, which its deadline is counted from.
type Deferred(request) {
  Deferred(ask: Ask(request), taken_ms: Int, at: step.Now)
}

/// Why a service could not start.
type StartFailure {
  NameTaken
}

/// The service as a permanent child of a supervisor, registered under `name`,
/// with `shutdown_ms` as its shutdown timeout. Askers find it by the name.
pub fn supervised(
  name name: Name(Call(message, outgoing)),
  settings settings: Settings(
    settings,
    state,
    request,
    message,
    answer,
    outgoing,
  ),
) -> ChildSpecification(Nil) {
  supervised_from(name:, shutdown_ms: settings.shutdown_ms, settings: fn() {
    Ok(settings)
  })
}

/// The service as `supervised` makes it, with its settings made by `settings` at each start
/// and each restart, so a restart's rule is made from what the world holds then. An `Error` from
/// it fails that start, and the supervisor counts it as a restart. The settings' own
/// `shutdown_ms` is not read: `shutdown_ms` is the child's, as it is known before any start.
pub fn supervised_from(
  name name: Name(Call(message, outgoing)),
  shutdown_ms shutdown_ms: Int,
  settings settings: fn() ->
    Result(
      Settings(settings, state, request, message, answer, outgoing),
      actor.StartError,
    ),
) -> ChildSpecification(Nil) {
  // The supervisor runs the start function, so its own pid is the parent.
  supervision.worker(fn() {
    use settings <- result.try(settings())
    start(settings:, parent: process.self(), name: Some(name))
    |> result.map(fn(started) { actor.Started(pid: started.pid, data: Nil) })
  })
  |> supervision.restart(supervision.Permanent)
  |> supervision.timeout(ms: shutdown_ms)
}

/// Starts a service with no name as a child of the supervisor that runs this
/// function, such as the map supervisor, giving the subject askers send their
/// calls to.
pub fn start_unnamed(
  settings: Settings(settings, state, request, message, answer, outgoing),
) -> actor.StartResult(Subject(Call(message, outgoing))) {
  start(settings:, parent: process.self(), name: None)
}

fn start(
  settings settings: Settings(
    settings,
    state,
    request,
    message,
    answer,
    outgoing,
  ),
  parent parent: Pid,
  name name: Option(Name(Call(message, outgoing))),
) -> actor.StartResult(Subject(Call(message, outgoing))) {
  actor.new_with_initialiser(5000, fn(subject) {
    initialise(subject:, settings:, parent:, name:) |> result.map_error(explain)
  })
  |> actor.on_message(handle)
  |> actor.start
}

/// The selector with what is told through the scope added, when the service has
/// one.
fn select_told(
  selector selector: process.Selector(Mail(message, answer, outgoing)),
  scope scope: Option(Scope(Call(message, outgoing))),
) -> process.Selector(Mail(message, answer, outgoing)) {
  case scope {
    Some(scope) -> group_registry.select_delivered(scope, selector, Called)
    None -> selector
  }
}

/// Registers the name (a named service) or makes the subject its callers send
/// to (an unnamed one), joins its address when it is found at one, traps exits
/// and takes `Started`.
fn initialise(
  subject subject: Subject(Mail(message, answer, outgoing)),
  settings settings: Settings(
    settings,
    state,
    request,
    message,
    answer,
    outgoing,
  ),
  parent parent: Pid,
  name name: Option(Name(Call(message, outgoing))),
) -> Result(
  actor.Initialised(
    Running(settings, state, request, message, answer, outgoing),
    Mail(message, answer, outgoing),
    Subject(Call(message, outgoing)),
  ),
  StartFailure,
) {
  process.send(subject, Begin)
  use calls <- result.try(case name {
    Some(name) ->
      process.register(process.self(), name)
      |> result.replace(process.named_subject(name))
      |> result.replace_error(NameTaken)
    None -> Ok(process.new_subject())
  })
  case settings.found_at {
    Some(FoundAt(scope:, address:)) ->
      group_registry.join(scope:, group: address, pid: process.self())
    Some(ToldThrough(..)) | None -> Nil
  }
  process.trap_exits(True)
  let elapsed = process.new_subject()
  let answers = process.new_subject()
  let rule = settings.rule
  let running =
    take(
      running: Running(
        settings:,
        parent:,
        state: rule.new(rule.settings),
        callers: dict.new(),
        next_caller: 1,
        watches: watch.new(),
        timers: timer_book.new(),
        elapsed:,
        unstarted: [],
        answers:,
        kept: asking.no_kept(),
        stopping: None,
        starting: True,
        deferred: None,
      ),
      now: settings.time.clock(input_kind(OwnEvent(Started))),
      event: OwnEvent(Started),
    )
  let running = Running(..running, starting: False)
  let selector =
    process.new_selector()
    |> process.select_other(Stray)
    |> process.select(subject)
    |> process.select_map(calls, Called)
    |> select_told(
      scope: option.map(settings.found_at, fn(found_at) { found_at.scope }),
    )
    |> process.select_map(elapsed, fn(fired) {
      TimerElapsed(timer: fired.timer, reference: fired.reference)
    })
    |> process.select_map(answers, fn(reply) {
      AnswerArrived(tag: reply.0, answer: reply.1)
    })
    |> process.select_trapped_exits(Exited)
    |> process.select_monitors(Ended)
  Ok(
    actor.initialised(running)
    |> actor.selecting(selector)
    |> actor.returning(calls),
  )
}

fn handle(
  running: Running(settings, state, request, message, answer, outgoing),
  mail: Mail(message, answer, outgoing),
) -> actor.Next(
  Running(settings, state, request, message, answer, outgoing),
  Mail(message, answer, outgoing),
) {
  case mail {
    Called(Call(message:, reply:)) -> {
      let number = running.next_caller
      let running =
        Running(
          ..running,
          callers: dict.insert(running.callers, number, reply),
          next_caller: number + 1,
        )
      let event = OwnEvent(Asked(caller: CallerId(number), message:))
      actor.continue(take(running:, now: clocked(running:, event:), event:))
    }
    Called(TellCall(message:)) -> {
      let event = OwnEvent(Told(message:))
      actor.continue(take(running:, now: clocked(running:, event:), event:))
    }
    Called(TellStamped(message:, stamp:)) ->
      actor.continue(take(
        running:,
        now: running.settings.time.caused(stamp),
        event: OwnEvent(Told(message:)),
      ))
    TimerElapsed(timer:, reference:) ->
      case timer_book.fired(timers: running.timers, timer:, reference:) {
        Ok(timers) -> {
          let event = OwnEvent(ServiceTimerFired(timer:))
          actor.continue(take(
            running: Running(..running, timers:),
            now: clocked(running:, event:),
            event:,
          ))
        }
        Error(Nil) -> actor.continue(running)
      }
    Begin ->
      case running.deferred {
        Some(Deferred(ask:, taken_ms:, at:)) ->
          actor.continue(asked(
            running: Running(..running, deferred: None),
            now: at,
            taken_ms:,
            ask:,
          ))
        None -> actor.continue(running)
      }
    Ended(down:) -> actor.continue(watch_ended(running:, down:))
    AnswerArrived(tag:, ..) ->
      actor.continue(
        Running(..running, kept: asking.drop_late(kept: running.kept, tag:)),
      )
    Stray(message:) -> {
      runtime.log_stray(message:, shell: "service shell")
      actor.continue(running)
    }
    Exited(exit:) ->
      case exit.pid == running.parent {
        True -> {
          let now = running.settings.time.clock(wire_recording.Stopping)
          actor.continue(take(
            running:,
            now:,
            event: Stopping(
              deadline_ms: now.monotonic_ms + running.settings.shutdown_ms,
            ),
          ))
        }
        False -> actor.continue(running)
      }
  }
}

/// Folds one input through the rule, then carries out the step. A step that ends
/// in an ask is followed by the ask's outcome as the next input (`asked`), before
/// anything else; a step that ends without one is followed (`settled`) by each
/// creature the step named that did not start as `CreatureNotStarted`, in the
/// order named, the end of each watch of a target no process holds as
/// `WatchEnded`, in the order opened, and a stop that arrived during an ask as
/// `Stopping`, each as the next input before the mailbox is read.
fn take(
  running running: Running(settings, state, request, message, answer, outgoing),
  now now: step.Now,
  event event: Event(ServiceEvent(message, answer)),
) -> Running(settings, state, request, message, answer, outgoing) {
  let rule = running.settings.rule
  let taken_ms = running.settings.time.node_monotonic_ms(now)
  let #(state, step) = rule.step(running.state, Input(now:, event:))
  let running = Running(..running, state:)
  case step {
    Effects(effects:) -> {
      let running = carry(running:, effects:, ending: False)
      running.settings.time.finished()
      settled(running:)
    }
    EffectsThenAsk(effects:, ask:) -> {
      let running = carry(running:, effects:, ending: False)
      running.settings.time.finished()
      case running.starting {
        True ->
          Running(..running, deferred: Some(Deferred(ask:, taken_ms:, at: now)))
        False -> asked(running:, now:, taken_ms:, ask:)
      }
    }
  }
}

/// What follows a step that ended without an ask.
fn settled(
  running running: Running(settings, state, request, message, answer, outgoing),
) -> Running(settings, state, request, message, answer, outgoing) {
  case running.unstarted {
    [CreatureUnstarted(watch:, reason:), ..later] ->
      next(
        running: Running(..running, unstarted: later),
        event: OwnEvent(CreatureNotStarted(watch:, reason:)),
      )
    [UnitRunning(watch:), ..later] ->
      next(
        running: Running(..running, unstarted: later),
        event: OwnEvent(UnitStarted(watch:)),
      )
    [UnitUnstarted(watch:, reason:), ..later] ->
      next(
        running: Running(..running, unstarted: later),
        event: OwnEvent(UnitNotStarted(watch:, reason:)),
      )
    [] ->
      case watch.next_unheld_end(running.watches), running.stopping {
        Ok(#(watch, watches)), _ ->
          next(
            running: Running(..running, watches:),
            event: WatchEnded(watch:, end: step.Crashed),
          )
        Error(Nil), Some(deadline_ms) ->
          next(
            running: Running(..running, stopping: None),
            event: Stopping(deadline_ms:),
          )
        Error(Nil), None -> running
      }
  }
}

/// Makes the ask the step ended in and takes its outcome as the next input. The
/// service takes no other input meanwhile (the wait receives only the answers, the
/// target's end and the exits), and a stop that arrived during an earlier ask gives
/// `StoppedWaiting` at once, with no call to the directory.
fn asked(
  running running: Running(settings, state, request, message, answer, outgoing),
  now now: step.Now,
  taken_ms taken_ms: Int,
  ask ask: Ask(request),
) -> Running(settings, state, request, message, answer, outgoing) {
  case running.stopping {
    Some(_) -> answered(running:, ask:, outcome: StoppedWaiting)
    None -> {
      let deadline = asking.real_deadline(taken_ms:, at: now, ask:)
      let started =
        asking.start(
          directory: running.settings.directory,
          request: ask.request,
          deadline:,
          answers: running.answers,
        )
      case started {
        asking.Decided(outcome:) -> answered(running:, ask:, outcome:)
        asking.Waiting(tag:, target:) ->
          waited(running:, ask:, tag:, target:, deadline:)
      }
    }
  }
}

/// Waits for the outcome of the ask whose request went to `target`, keeps what the
/// wait keeps and notes a stop it took, then takes the outcome. The wait is given no stop
/// allowance, so it ends at the parent's exit whatever its target is, as `ParentStopping`,
/// and the outcome's input is read at that time: the stop's deadline is the service's
/// shutdown time from that reading. The value of `Finished.stop` is not used, since it
/// would add the node's time between the two reads to a clock a test drives.
fn waited(
  running running: Running(settings, state, request, message, answer, outgoing),
  ask ask: Ask(request),
  tag tag: Reference,
  target target: asking.Target,
  deadline deadline: Deadline,
) -> Running(settings, state, request, message, answer, outgoing) {
  let asking.Finished(waited:, kept:, stop:) =
    asking.wait(
      answers: running.answers,
      tag:,
      target:,
      parent: running.parent,
      kept: running.kept,
      deadline:,
      stop_allowance_ms: 0,
    )
  let outcome = asking.outcome(waited)
  let event = OwnEvent(ServiceAnswered(ask: ask.ask, outcome:))
  let known = clocked(running:, event:)
  let stopping = case stop {
    Some(_) -> Some(known.monotonic_ms + running.settings.shutdown_ms)
    None -> running.stopping
  }
  take(running: Running(..running, kept:, stopping:), now: known, event:)
}

/// Takes the outcome of the ask as the rule's next input.
fn answered(
  running running: Running(settings, state, request, message, answer, outgoing),
  ask ask: Ask(request),
  outcome outcome: Outcome(answer),
) -> Running(settings, state, request, message, answer, outgoing) {
  next(running:, event: OwnEvent(ServiceAnswered(ask: ask.ask, outcome:)))
}

/// Takes `event` as the next input, at the time the clock gives for its kind.
fn next(
  running running: Running(settings, state, request, message, answer, outgoing),
  event event: Event(ServiceEvent(message, answer)),
) -> Running(settings, state, request, message, answer, outgoing) {
  take(running:, now: clocked(running:, event:), event:)
}

/// Carries out the effects in order. A `Stop` among them does not end the
/// step: the effects after it are carried out, then the process ends.
fn carry(
  running running: Running(settings, state, request, message, answer, outgoing),
  effects effects: List(Effect(ServiceEffect(outgoing))),
  ending ending: Bool,
) -> Running(settings, state, request, message, answer, outgoing) {
  case effects {
    [] ->
      case ending {
        True -> {
          running.settings.time.finished()
          stop()
        }
        False -> running
      }
    [effect, ..later] ->
      case effect {
        OwnEffect(Reply(caller: CallerId(number), answer:)) ->
          case dict.get(running.callers, number) {
            Ok(reply) -> {
              reply(answer)
              carry(
                running: Running(
                  ..running,
                  callers: dict.delete(running.callers, number),
                ),
                effects: later,
                ending:,
              )
            }
            Error(Nil) ->
              panic as "a rule replied to a caller it was not asked by, or answered one twice"
          }
        step.Log(line:) -> {
          runtime.log(line.level, line.text, line.about)
          carry(running:, effects: later, ending:)
        }
        step.Stop -> carry(running:, effects: later, ending: True)
        OwnEffect(Send(to:, message:)) ->
          carry(
            running: deliver(running:, to:, message:),
            effects: later,
            ending:,
          )
        OwnEffect(StartServiceTimer(timer:, after_ms:)) ->
          carry(
            running: start_timer(running:, timer:, after_ms:),
            effects: later,
            ending:,
          )
        OwnEffect(CancelServiceTimer(timer:)) ->
          carry(
            running: Running(
              ..running,
              timers: timer_book.cancel(timers: running.timers, timer:),
            ),
            effects: later,
            ending:,
          )
        OwnEffect(StartCreature(watch:, creature:)) ->
          carry(
            running: start_creature(running:, watch:, creature:),
            effects: later,
            ending:,
          )
        OwnEffect(StartUnit(watch:, address:, launch:)) ->
          case later {
            [] ->
              carry(
                running: start_unit(running:, watch:, address:, launch:),
                effects: later,
                ending:,
              )
            [_, ..] ->
              panic as "a rule put an effect after StartUnit, which ends its step"
          }
        step.Watch(watch:, target:) ->
          carry(
            running: open_watch(running:, watch:, target:),
            effects: later,
            ending:,
          )
        step.Unwatch(watch:) ->
          carry(running: close_watch(running:, watch:), effects: later, ending:)
      }
  }
}

/// Hands the message to the process at the address, or drops it when no
/// process runs there.
fn deliver(
  running running: Running(settings, state, request, message, answer, outgoing),
  to to: step.Address,
  message message: outgoing,
) -> Running(settings, state, request, message, answer, outgoing) {
  case to {
    step.Connection(..) -> running.settings.time.dispatched()
    step.Sessions
    | step.HandOff
    | step.Store
    | step.Maps
    | step.Map(..)
    | step.Unit(..)
    | step.Creature(..)
    | step.CharacterNamed(..)
    | step.ZoneChannel(..)
    | step.RealmChannel(..)
    | step.GuildChannel(..)
    | step.HomeVisitors(..)
    | step.CustomChannel(..)
    | step.WhoIndex
    | step.WhoTable
    | step.Groups
    | step.Guilds
    | step.Channels
    | step.Trades -> Nil
  }
  let _delivered = running.settings.reach.send(to, message)
  running
}

/// Starts the timer the rule named, whose firing arrives with a reference of its
/// own; an id already running is a bug, and ends the process.
fn start_timer(
  running running: Running(settings, state, request, message, answer, outgoing),
  timer timer: TimerId,
  after_ms after_ms: Int,
) -> Running(settings, state, request, message, answer, outgoing) {
  let started =
    timer_book.start(timers: running.timers, timer:, schedule: fn(reference) {
      running.settings.time.schedule(
        running.elapsed,
        timer,
        reference,
        after_ms,
      )
    })
  case started {
    Ok(timers) -> Running(..running, timers:)
    Error(Nil) -> {
      runtime.log(
        LogError,
        "a rule started a timer whose id is already running, which the service shell does not carry out",
        step.no_one,
      )
      panic as "a rule started a timer whose id is already running"
    }
  }
}

/// Starts the creature through the settings' `reach`, and watches it under the
/// rule's watch when it runs; one that did not start is kept to be given to the
/// rule as `CreatureNotStarted` once the step's effects are carried out.
fn start_creature(
  running running: Running(settings, state, request, message, answer, outgoing),
  watch watch: WatchId,
  creature creature: CreatureStart,
) -> Running(settings, state, request, message, answer, outgoing) {
  case running.settings.reach.start_creature(creature) {
    Ok(Nil) ->
      open_watch(
        running:,
        watch:,
        target: step.Creature(
          map: creature.map,
          incarnation: creature.incarnation,
          unit_id: creature.unit_id,
          life: creature.life,
        ),
      )
    Error(error) ->
      Running(
        ..running,
        unstarted: list.append(running.unstarted, [
          CreatureUnstarted(
            watch:,
            reason: service.describe_start_child_error(error),
          ),
        ]),
      )
  }
}

/// Starts the unit through the settings' `reach` and watches it as `Unit(address)` under the
/// rule's watch when it runs; the outcome, `UnitStarted` or `UnitNotStarted`, is kept to be given
/// to the rule as the next input once the step's effects are carried out. The effects after
/// `StartUnit` in a step are a rule's bug (`carry` ends the process on one).
fn start_unit(
  running running: Running(settings, state, request, message, answer, outgoing),
  watch watch: WatchId,
  address address: UnitAddress,
  launch launch: outgoing,
) -> Running(settings, state, request, message, answer, outgoing) {
  case running.settings.reach.start_unit(launch) {
    Ok(Nil) ->
      Running(
        ..open_watch(running:, watch:, target: step.Unit(address:)),
        unstarted: list.append(running.unstarted, [UnitRunning(watch:)]),
      )
    Error(error) ->
      Running(
        ..running,
        unstarted: list.append(running.unstarted, [
          UnitUnstarted(
            watch:,
            reason: service.describe_start_child_error(error),
          ),
        ]),
      )
  }
}

/// Monitors the process at the address under the watch's id.
fn open_watch(
  running running: Running(settings, state, request, message, answer, outgoing),
  watch watch: WatchId,
  target target: step.Address,
) -> Running(settings, state, request, message, answer, outgoing) {
  Running(
    ..running,
    watches: watch.open(
      watches: running.watches,
      watch:,
      address: target,
      target: result.map(running.settings.reach.locate(target), watch.Watched),
      shell: "service shell",
    ),
  )
}

/// Drops the watch's monitor, and the DOWN already waiting for it.
fn close_watch(
  running running: Running(settings, state, request, message, answer, outgoing),
  watch watch: WatchId,
) -> Running(settings, state, request, message, answer, outgoing) {
  Running(..running, watches: watch.close(watches: running.watches, watch:))
}

/// Takes the end of a watched process as `WatchEnded` with the id of its
/// watch, and forgets the watch; the end of a kept ask's target only forgets the
/// kept ask, and the DOWN of a monitor the shell holds under neither is dropped.
fn watch_ended(
  running running: Running(settings, state, request, message, answer, outgoing),
  down down: process.Down,
) -> Running(settings, state, request, message, answer, outgoing) {
  let monitor = runtime.down_monitor(down)
  case asking.ended(kept: running.kept, monitor:) {
    Ok(kept) -> Running(..running, kept:)
    Error(Nil) ->
      case watch.ended(watches: running.watches, monitor:) {
        Ok(#(watch, watches)) ->
          next(
            running: Running(..running, watches:),
            event: WatchEnded(
              watch:,
              end: runtime.end_kind(runtime.down_reason(down)),
            ),
          )
        Error(Nil) -> running
      }
  }
}

/// Exits with the reason `shutdown`.
fn stop() -> a {
  runtime.exit_now(Shutdown)
}

fn explain(_failure: StartFailure) -> String {
  "the service's name is already registered"
}
