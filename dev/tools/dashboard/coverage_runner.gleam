//// The coverage runner: the one process that reads the checkout's key and runs
//// the coverage tool for it while a dashboard page is open. It decides nothing:
//// `coverage_reading`'s rule decides, and this process stamps the inputs,
//// carries out the effects in order and turns everything it sees into inputs.
////
//// ```text
//// page runtime ──subscribe──► runner ──ReadKey / StartRun──► worker (one per read, one per run)
////      ▲                        │  ▲  │                          │ runs coverage.sh key | run
////      └──── Held ◄─────────────┘  │  └─ monitor ────────────────┤
//// timer ──Tick──► runner ◄── KeyRead / RunEnded ─────────────────┘
//// ```
////
//// - The pages are `subscribers`': the first starts the one timer chain, which
////   asks for a key read at each tick, and the last ends it. A page that ends is
////   reported by its monitor.
//// - A read and a run are each a worker, a temporary child of the worker factory,
////   so that the runner is never held by a script that runs for minutes. The
////   worker's own end is watched by a monitor: a worker that ends before it
////   reports is a failure of its run, and one the factory cannot start is told
////   to the runner as a message to itself, so the effects of the input that
////   asked for it are all carried out first.
//// - A run's worker has the script's port open, and the script ends the tool and
////   its group when that port closes (`coverage.sh`), so the end of the worker
////   ends the tool. The runner, the factory and the dashboard are rebuilt in one
////   subtree, the runner first: the runner's end ends the factory and its worker
////   before the replacement starts, the script then ends the tool, and the
////   replacement keeps nothing.
//// - The runner holds no password: `coverage.sh` reads the play database's from
////   `env.sh`, as `control.sh` does.
////
//// Gaps are stated in `coverage_reading`'s header.

import genesis_prime/platform/service/service
import genesis_prime/platform/step/runtime
import gleam/erlang/process.{type Name, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}
import tools/dashboard/coverage_reading
import tools/dashboard/script
import tools/dashboard/subscribers.{type Subscribers}

/// How long a start waits for the runner's initialiser.
const initialiser_ms = 1000

/// How long the supervisor waits for the runner, and the factory for a worker,
/// to stop.
const shutdown_ms = 1000

/// What the runner is told. A page's calls (`subscribe`), the timer, the
/// workers and the monitors send these.
pub opaque type Message {
  Pages(request: subscribers.Request(Told))
  Tick(chain: Int)
  KeyScripted(id: Int, result: Result(script.Finished, script.Failure))
  RunScripted(id: Int, result: Result(script.Finished, script.Failure))
  WorkerNotStarted(id: Int, reason: String)
  MonitorDown(down: process.Down)
}

/// What a page is handed: what the runner holds.
pub type Told =
  coverage_reading.Held

/// The runner is not running: a page's subscribe is not waited for.
pub type NotRunning {
  NotRunning
}

/// One read or run for a worker: run the script once with these arguments and
/// report back with the message `answer` makes of what it gave.
pub opaque type Job {
  Job(
    id: Int,
    script: String,
    arguments: List(String),
    environment: List(#(String, String)),
    deadline_ms: Int,
    answer: fn(Result(script.Finished, script.Failure)) -> Message,
    runner: Subject(Message),
  )
}

/// What the runner is made of: the script and the environment it runs with, the
/// deadline of a key read and of a run, how often the key is read while a page
/// is open, the cap of a text, the clock (monotonic milliseconds) that stamps a
/// run's end, the arm of the timer and the name of the worker factory.
pub type Settings {
  Settings(
    script: String,
    environment: List(#(String, String)),
    key_deadline_ms: Int,
    run_deadline_ms: Int,
    interval_ms: Int,
    text_max_bytes: Int,
    now_ms: fn() -> Int,
    arm: subscribers.Arm(Message),
    workers: Name(factory_supervisor.Message(Job, Nil)),
  )
}

/// The worker of the read or run that is in flight, and the monitor that
/// reports its end.
type Worker {
  Worker(id: Int, monitor: process.Monitor)
}

type State {
  State(
    settings: Settings,
    self: Subject(Message),
    rule: coverage_reading.State,
    pages: Subscribers(Told, Message),
    worker: Option(Worker),
  )
}

/// The runner as a child of a supervisor, registered under `name` so that a
/// restarted runner is reached by the same name.
pub fn supervised(
  settings settings: Settings,
  name name: Name(Message),
) -> ChildSpecification(Subject(Message)) {
  service.named_worker(builder: builder(settings), name:, shutdown_ms:)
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
      rule: coverage_reading.new(cap_bytes: settings.text_max_bytes),
      pages: subscribers.new(
        owner: self,
        interval_ms: settings.interval_ms,
        arm: settings.arm,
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

/// The factory of the runner's workers, one temporary child for each read and
/// each run.
pub fn worker_factory(
  name name: Name(factory_supervisor.Message(Job, Nil)),
) -> ChildSpecification(factory_supervisor.Supervisor(Job, Nil)) {
  service.temporary_factory(name:, shutdown_ms:, start: start_worker)
}

/// A worker: a process linked to the factory, so that the factory's end ends it
/// (and with it the script's port, which ends the tool), that runs the job and
/// tells the runner how it ended. Its own end before it reports is the
/// monitor's to report.
fn start_worker(job: Job) -> actor.StartResult(Nil) {
  let pid =
    process.spawn(fn() {
      process.send(
        job.runner,
        job.answer(script.run_with(
          path: job.script,
          arguments: job.arguments,
          environment: job.environment,
          deadline_ms: job.deadline_ms,
        )),
      )
    })
  Ok(actor.Started(pid:, data: Nil))
}

// WHAT A PAGE CALLS -----------------------------------------------------------

/// Subscribes a page: it is handed what the runner holds now, and again at
/// each change.
pub fn subscribe(
  runner runner: Name(Message),
  subscriber subscriber: Subject(Told),
) -> Result(Nil, NotRunning) {
  let message = Pages(subscribers.Join(subscriber:))
  case service.send_by_name(name: runner, message:) {
    Ok(_) -> Ok(Nil)
    Error(Nil) -> Error(NotRunning)
  }
}

/// How many pages are subscribed, as of the runner's handling of everything
/// sent to it before this. Waits as long as the runner takes.
pub fn subscriber_count(runner runner: Name(Message)) -> Int {
  process.call_forever(process.named_subject(runner), fn(reply) {
    Pages(subscribers.Count(reply:))
  })
}

// THE SHELL -------------------------------------------------------------------

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  actor.continue(case message {
    Pages(request:) -> paged(state, request)
    Tick(chain:) ->
      case subscribers.next_tick(state.pages, chain:) {
        Ok(pages) ->
          ruled(State(..state, pages:), coverage_reading.Ticked, joined: None)
        Error(Nil) -> state
      }
    KeyScripted(id:, result:) ->
      ruled(
        state,
        coverage_reading.KeyRead(id:, key: coverage_reading.key_from(result:)),
        joined: None,
      )
    RunScripted(id:, result:) ->
      ruled(
        state,
        coverage_reading.RunEnded(id:, result:, at_ms: state.settings.now_ms()),
        joined: None,
      )
    WorkerNotStarted(id:, reason:) ->
      ruled(
        state,
        coverage_reading.WorkerNotStarted(id:, reason:),
        joined: None,
      )
    MonitorDown(down:) -> down_of(state, down)
  })
}

/// A page's join or end, as the rule is told it; the page that joined is handed
/// what is held.
fn paged(state: State, request: subscribers.Request(Told)) -> State {
  let #(pages, handled) = subscribers.handle(subscribers: state.pages, request:)
  let state = State(..state, pages:)
  case handled {
    subscribers.PageJoined(subscriber:, first:) ->
      ruled(
        state,
        coverage_reading.PageJoined(first:),
        joined: Some(subscriber),
      )
    subscribers.PageLeft(last:) ->
      ruled(state, coverage_reading.PageLeft(last:), joined: None)
    subscribers.Unchanged -> state
  }
}

/// The report of a monitor: the worker's end, or else a page's.
fn down_of(state: State, down: process.Down) -> State {
  case state.worker {
    Some(Worker(id:, monitor:)) if monitor == down.monitor ->
      ruled(
        State(..state, worker: None),
        coverage_reading.WorkerDown(
          id:,
          reason: runtime.describe_exit(runtime.down_reason(down)),
        ),
        joined: None,
      )
    _ -> paged(state, subscribers.Ended(down:))
  }
}

/// Gives the rule the event, keeps the state it gives back, stops watching a
/// worker whose read or run it has ended, and carries out its effects in order.
fn ruled(
  state: State,
  event: coverage_reading.Event,
  joined joined: Option(Subject(Told)),
) -> State {
  let #(rule, effects) = coverage_reading.rule(state: state.rule, event:)
  let state = release_worker(State(..state, rule:))
  list.fold(effects, state, fn(state, effect) {
    carry_out(state, effect, joined)
  })
}

fn carry_out(
  state: State,
  effect: coverage_reading.Effect,
  joined: Option(Subject(Told)),
) -> State {
  case effect {
    coverage_reading.ReadKey(id:) ->
      in_worker(
        state,
        Job(
          id:,
          script: state.settings.script,
          arguments: ["key"],
          environment: state.settings.environment,
          deadline_ms: state.settings.key_deadline_ms,
          answer: fn(result) { KeyScripted(id:, result:) },
          runner: state.self,
        ),
      )
    coverage_reading.StartRun(key: _, id:) ->
      in_worker(
        state,
        Job(
          id:,
          script: state.settings.script,
          arguments: ["run"],
          environment: state.settings.environment,
          deadline_ms: state.settings.run_deadline_ms,
          answer: fn(result) { RunScripted(id:, result:) },
          runner: state.self,
        ),
      )
    coverage_reading.Publish -> {
      list.each(subscribers.subjects(state.pages), tell(_, state.rule))
      state
    }
    coverage_reading.HandHeld -> {
      case joined {
        Some(page) -> tell(page, state.rule)
        None -> Nil
      }
      state
    }
  }
}

/// Starts the job's worker and watches it. A worker that cannot be started ends
/// the read or run as not started, through a message to the runner itself, so
/// that the effects of the event that asked for it are all carried out first.
fn in_worker(state: State, job: Job) -> State {
  case service.start_child(supervisor: state.settings.workers, argument: job) {
    Ok(started) ->
      State(
        ..state,
        worker: Some(Worker(id: job.id, monitor: process.monitor(started.pid))),
      )
    Error(error) -> {
      process.send(
        state.self,
        WorkerNotStarted(
          id: job.id,
          reason: service.describe_start_child_error(error),
        ),
      )
      state
    }
  }
}

/// Stops watching a worker whose read or run is no longer what the rule waits
/// for.
fn release_worker(state: State) -> State {
  let waited = case coverage_reading.activity(state.rule) {
    coverage_reading.Idle -> None
    coverage_reading.ReadingKey(id:) | coverage_reading.Running(key: _, id:) ->
      Some(id)
  }
  case state.worker {
    Some(Worker(id:, monitor:)) if Some(id) != waited -> {
      process.demonitor_process(monitor)
      State(..state, worker: None)
    }
    _ -> state
  }
}

/// Tells a page what is held.
fn tell(page: Subject(Told), rule: coverage_reading.State) -> Nil {
  process.send(page, coverage_reading.held(state: rule))
}
