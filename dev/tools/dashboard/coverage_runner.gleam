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
////   subtree, the runner first: the runner's end ends the factory, its worker and
////   the tool before the replacement starts, and the replacement keeps nothing.
//// - The runner holds no password: `coverage.sh` reads the play database's from
////   `env.sh`, as `control.sh` does.
////
//// Gaps are stated in `coverage_reading`'s header.

import gleam/erlang/process.{type Name, type Subject}
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}
import tools/dashboard/coverage_reading
import tools/dashboard/subscribers

/// What the runner is told. A page's calls (`subscribe`), the timer, the
/// workers and the monitors send these.
pub opaque type Message {
  Stub
}

/// What a page is handed: what the runner holds.
pub type Told =
  coverage_reading.Held

/// The runner is not running: a page's subscribe is not waited for.
pub type NotRunning {
  NotRunning
}

/// One read or run for a worker: run the script once and report back.
pub opaque type Job {
  Job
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

/// The runner as a child of a supervisor, registered under `name` so that a
/// restarted runner is reached by the same name.
pub fn supervised(
  settings _settings: Settings,
  name _name: Name(Message),
) -> ChildSpecification(Subject(Message)) {
  panic as "the coverage runner is not built"
}

/// The factory of the runner's workers, one temporary child for each read and
/// each run.
pub fn worker_factory(
  name _name: Name(factory_supervisor.Message(Job, Nil)),
) -> ChildSpecification(factory_supervisor.Supervisor(Job, Nil)) {
  let _job = Job
  panic as "the coverage worker factory is not built"
}

/// Subscribes a page: it is handed what the runner holds now, and again at
/// each change.
pub fn subscribe(
  runner _runner: Name(Message),
  subscriber _subscriber: Subject(Told),
) -> Result(Nil, NotRunning) {
  panic as "the coverage runner is not built"
}

/// How many pages are subscribed, as of the runner's handling of everything
/// sent to it before this. Waits as long as the runner takes.
pub fn subscriber_count(runner _runner: Name(Message)) -> Int {
  let _message = Stub
  panic as "the coverage runner is not built"
}
