//// The commander: the one process that runs the Controls page's commands. It
//// decides nothing: `control`'s rule decides, and this process stamps `now`
//// on each input, carries out the effects in order and turns everything it
//// sees into inputs.
////
//// ```text
//// page runtime ──ask / confirm / cancel / join──► commander ──Run──► worker (one per command)
////      ▲                                            │  ▲  │               │ runs control.sh to its end
////      └──── Changed(standing) / Refused ───────────┘  │  └─ monitor ─────┤
//// timer ──OfferExpired / Overdue──► commander ◄─ Finished / NotStarted ────┘
//// ```
////
//// - A tab is known by the process that owns the subject it joined with. Each
////   change of the commander's standing is told to every tab as that tab's own
////   view of it (its offer, or that another tab's offer stands), and a tab
////   that joins is told the standing at once. A refusal is told to the tab it
////   refuses.
//// - The pages are `subscribers`'. The commander has no timer chain, so it
////   gives them an arm that arms nothing and a tick that is never sent; a tab's
////   end is reported by its monitor, as for the other pollers.
//// - A command runs in a worker, a temporary child of the worker factory, so
////   that the commander is never held by a script that runs for minutes. The
////   worker's own end is watched by a monitor: a worker that ends before it
////   reports ends the command as lost.
//// - The commander's two timers (an offer's life, a command's overdue age) are
////   armed through `Arm`. A timer's message carries the id it was armed for and
////   the rule drops one of an id that no longer stands, so a timer is never
////   cancelled.
//// - A tab, the commander or the dashboard that ends does not end a command: the
////   worker has no deadline and sends the script no signal (`script.run_to_end`).
////   The commander keeps no state that a restart cannot rebuild but the standing
////   itself: a restart of the commander loses an offer or the knowledge that a
////   command runs, and the update lock the script holds refuses the next one.

import genesis_prime/platform/service/service
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}
import tools/dashboard/control
import tools/dashboard/host_reading.{type Reading}
import tools/dashboard/script
import tools/dashboard/subscribers.{type Subscribers}

/// How long a start waits for the commander's initialiser.
const initialiser_ms = 1000

/// How long the supervisor waits for the commander, and the factory for a
/// worker, to stop.
const shutdown_ms = 1000

/// What the commander is told. A tab's calls (`ask`, `confirm`, `cancel`,
/// `subscribe`) and the timers, the workers and the monitors send these.
pub opaque type Message {
  Pages(request: subscribers.Request(Told))
  Tick(chain: Int)
  Asking(tab: Pid, action: control.Action, reading: Option(Reading))
  Confirming(tab: Pid, token: String, reading: Option(Reading))
  Cancelling(tab: Pid)
  Happened(input: control.Input(Pid))
  MonitorDown(down: process.Down)
}

/// What the commander tells a tab: what it now holds and the last result, or
/// why its ask or confirm was refused.
pub type Told {
  Changed(standing: control.Standing)
  Refused(refusal: control.Refusal)
}

/// The commander is not running: an ask is not waited for.
pub type NotRunning {
  NotRunning
}

/// One command's work for a worker: run the script once and report back.
pub opaque type Job {
  Job(
    command: Int,
    action: control.Action,
    runner: fn(control.Action) -> Result(script.Finished, script.Failure),
    commander: Subject(Message),
  )
}

/// What the commander is made of: the clock, the arm of its timers, the
/// minting of an offer's token, the script runner (`control.sh` in the
/// dashboard, a fake in a test) and the name of the worker factory.
pub type Settings {
  Settings(
    now_ms: fn() -> Int,
    arm: subscribers.Arm(Message),
    token: fn() -> String,
    runner: fn(control.Action) -> Result(script.Finished, script.Failure),
    workers: Name(factory_supervisor.Message(Job, Nil)),
  )
}

/// The worker of the command that runs, and the monitor that reports its end.
type Worker {
  Worker(command: Int, monitor: process.Monitor)
}

type State {
  State(
    settings: Settings,
    self: Subject(Message),
    rule: control.State(Pid),
    pages: Subscribers(Told, Message),
    worker: Option(Worker),
  )
}

/// The commander as a child of a supervisor, registered under `name` so that a
/// restarted commander is reached by the same name.
pub fn supervised(
  settings settings: Settings,
  name name: Name(Message),
) -> ChildSpecification(Subject(Message)) {
  supervision.worker(fn() { actor.start(actor.named(builder(settings), name)) })
  |> supervision.timeout(shutdown_ms)
}

fn builder(
  settings: Settings,
) -> actor.Builder(State, Message, Subject(Message)) {
  actor.new_with_initialiser(initialiser_ms, fn(self) {
    let selector =
      process.new_selector()
      |> process.select(self)
      |> process.select_monitors(MonitorDown)
    State(
      settings:,
      self:,
      rule: control.new(),
      pages: subscribers.new(
        owner: self,
        interval_ms: 0,
        arm: fn(_to, _after_ms, _message) { fn() { Nil } },
        tick: Tick,
      ),
      worker: None,
    )
    |> actor.initialised
    |> actor.selecting(selector)
    |> actor.returning(self)
    |> Ok
  })
  |> actor.on_message(handle)
}

/// The factory of the commander's workers, one temporary child for each
/// command.
pub fn worker_factory(
  name name: Name(factory_supervisor.Message(Job, Nil)),
) -> ChildSpecification(factory_supervisor.Supervisor(Job, Nil)) {
  service.temporary_factory(name:, shutdown_ms:, start: start_worker)
}

/// A worker: a process linked to the factory, so that the factory's end ends it,
/// that runs the job and tells the commander how it ended. Its own end before
/// it reports is the monitor's to report.
fn start_worker(job: Job) -> actor.StartResult(Nil) {
  let pid = process.spawn(fn() { process.send(job.commander, run(job)) })
  Ok(actor.Started(pid:, data: Nil))
}

fn run(job: Job) -> Message {
  Happened(case job.runner(job.action) {
    Ok(script.Finished(output:, status:)) ->
      control.Finished(
        command: job.command,
        status:,
        last_line: control.last_line(output),
      )
    Error(failure) ->
      control.NotStarted(
        command: job.command,
        reason: script.describe_failure(failure:, script: "the control script"),
      )
  })
}

// WHAT A TAB CALLS ------------------------------------------------------------

/// Subscribes a tab: it is told each change of the commander's standing, and the
/// standing now.
pub fn subscribe(
  commander commander: Name(Message),
  subscriber subscriber: Subject(Told),
) -> Result(Nil, NotRunning) {
  sent(commander, Pages(subscribers.Join(subscriber:)))
}

/// A tab asks to be offered an action, on the reading it holds.
pub fn ask(
  commander commander: Name(Message),
  tab tab: Pid,
  action action: control.Action,
  reading reading: Option(Reading),
) -> Result(Nil, NotRunning) {
  sent(commander, Asking(tab:, action:, reading:))
}

/// A tab confirms its offer with the offer's token, on the reading it holds
/// now: the rule checks the offer's plan against it again.
pub fn confirm(
  commander commander: Name(Message),
  tab tab: Pid,
  token token: String,
  reading reading: Option(Reading),
) -> Result(Nil, NotRunning) {
  sent(commander, Confirming(tab:, token:, reading:))
}

/// A tab cancels its offer.
pub fn cancel(
  commander commander: Name(Message),
  tab tab: Pid,
) -> Result(Nil, NotRunning) {
  sent(commander, Cancelling(tab:))
}

/// Sends the commander a message by its name, once and without waiting: a name
/// that no process holds is an error at once.
fn sent(name: Name(Message), message: Message) -> Result(Nil, NotRunning) {
  case service.send_by_name(name:, message:) {
    Ok(_) -> Ok(Nil)
    Error(Nil) -> Error(NotRunning)
  }
}

// THE SHELL -------------------------------------------------------------------

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  actor.continue(case message {
    Pages(request:) -> paged(state, request)
    Tick(chain: _) -> state
    Asking(tab:, action:, reading:) ->
      ruled(
        state,
        control.Ask(
          tab:,
          token: state.settings.token(),
          action:,
          reading:,
          now: state.settings.now_ms(),
        ),
      )
    Confirming(tab:, token:, reading:) ->
      ruled(
        state,
        control.Confirm(tab:, token:, reading:, now: state.settings.now_ms()),
      )
    Cancelling(tab:) -> ruled(state, control.Cancel(tab:))
    Happened(input:) -> ruled(state, input)
    MonitorDown(down:) -> down_of(state, down)
  })
}

/// A page's join or end: a page that joined is told the standing, its own view
/// of it.
fn paged(state: State, request: subscribers.Request(Told)) -> State {
  let #(pages, handled) = subscribers.handle(subscribers: state.pages, request:)
  case handled {
    subscribers.PageJoined(subscriber:, first: _) ->
      tell(subscriber, state.rule)
    subscribers.PageLeft(last: _) | subscribers.Unchanged -> Nil
  }
  State(..state, pages:)
}

/// The report of a monitor: the worker's end, or else a tab's.
fn down_of(state: State, down: process.Down) -> State {
  case state.worker {
    Some(Worker(command:, monitor:)) if monitor == down.monitor ->
      ruled(State(..state, worker: None), control.WorkerDown(command:))
    _ -> paged(state, subscribers.Ended(down:))
  }
}

/// Gives the rule the input, keeps the state it gives back and carries out its
/// effects in order. A worker whose command the rule has ended is no longer
/// watched.
fn ruled(state: State, input: control.Input(Pid)) -> State {
  let #(rule, effects) = control.rule(state: state.rule, input:)
  let state = State(..state, rule:)
  let state = list.fold(effects, state, carry_out)
  release_worker(state)
}

fn carry_out(state: State, effect: control.Effect(Pid)) -> State {
  case effect {
    control.Run(command:, action:) -> run_in_worker(state, command, action)
    control.ExpireOffer(offer:, after_ms:) ->
      armed(state, after_ms, Happened(control.OfferExpired(offer:)))
    control.WatchOverdue(command:, after_ms:) ->
      armed(state, after_ms, Happened(control.Overdue(command:)))
    control.Publish -> {
      list.each(subscribers.subjects(state.pages), tell(_, state.rule))
      state
    }
    control.Refuse(tab:, refusal:) -> {
      list.each(subscribers.subjects(state.pages), fn(subject) {
        case process.subject_owner(subject) {
          Ok(owner) if owner == tab -> process.send(subject, Refused(refusal:))
          _ -> Nil
        }
      })
      state
    }
  }
}

/// Arms a timer for the commander's own message. It is not cancelled: the rule
/// drops a timer's message of an id that no longer stands.
fn armed(state: State, after_ms: Int, message: Message) -> State {
  let _cancel = state.settings.arm(state.self, after_ms, message)
  state
}

/// Starts the command's worker and watches it. A worker that cannot be started
/// ends the command as not run, through a message to the commander itself, so
/// that the effects of the confirm are all carried out before it ends.
fn run_in_worker(state: State, command: Int, action: control.Action) -> State {
  let job =
    Job(command:, action:, runner: state.settings.runner, commander: state.self)
  case service.start_child(supervisor: state.settings.workers, argument: job) {
    Ok(started) ->
      State(
        ..state,
        worker: Some(Worker(command:, monitor: process.monitor(started.pid))),
      )
    Error(error) -> {
      process.send(
        state.self,
        Happened(control.NotStarted(
          command:,
          reason: "the worker was not started: "
            <> service.describe_start_child_error(error),
        )),
      )
      state
    }
  }
}

/// Stops watching a worker whose command is no longer the one that runs.
fn release_worker(state: State) -> State {
  case state.worker, state.rule.phase {
    Some(Worker(command:, ..)), control.Running(running)
      if running.id == command
    -> state
    Some(Worker(monitor:, ..)), _ -> {
      process.demonitor_process(monitor)
      State(..state, worker: None)
    }
    None, _ -> state
  }
}

/// Tells a page its own view of the standing.
fn tell(subscriber: Subject(Told), rule: control.State(Pid)) -> Nil {
  case process.subject_owner(subscriber) {
    Ok(tab) ->
      process.send(subscriber, Changed(control.standing(state: rule, tab:)))
    Error(Nil) -> Nil
  }
}
