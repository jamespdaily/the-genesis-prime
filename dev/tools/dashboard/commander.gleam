//// The commander: the one process that runs the Controls page's commands. It
//// decides nothing: `control`'s rule decides, and this process stamps `now`
//// on each input, carries out the effects in order and turns everything it
//// sees into inputs.

import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/option.{type Option}
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}
import tools/dashboard/control
import tools/dashboard/host_reading.{type Reading}
import tools/dashboard/script
import tools/dashboard/subscribers

/// What the commander is told.
pub opaque type Message {
  NotBuilt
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
  Job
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

/// The commander as a child of a supervisor, registered under `name`.
pub fn supervised(
  settings _settings: Settings,
  name _name: Name(Message),
) -> ChildSpecification(Subject(Message)) {
  let _message = NotBuilt
  panic as "commander.supervised is not built"
}

/// The factory of the commander's workers, one temporary child for each
/// command.
pub fn worker_factory(
  name _name: Name(factory_supervisor.Message(Job, Nil)),
) -> ChildSpecification(factory_supervisor.Supervisor(Job, Nil)) {
  let _job = Job
  panic as "commander.worker_factory is not built"
}

/// Subscribes a tab: it is told each change of the commander's standing.
pub fn subscribe(
  commander _commander: Name(Message),
  subscriber _subscriber: Subject(Told),
) -> Result(Nil, NotRunning) {
  panic as "commander.subscribe is not built"
}

/// A tab asks to be offered an action, on the reading it holds.
pub fn ask(
  commander _commander: Name(Message),
  tab _tab: Pid,
  action _action: control.Action,
  reading _reading: Option(Reading),
) -> Result(Nil, NotRunning) {
  panic as "commander.ask is not built"
}

/// A tab confirms its offer with the offer's token.
pub fn confirm(
  commander _commander: Name(Message),
  tab _tab: Pid,
  token _token: String,
) -> Result(Nil, NotRunning) {
  panic as "commander.confirm is not built"
}

/// A tab cancels its offer.
pub fn cancel(
  commander _commander: Name(Message),
  tab _tab: Pid,
) -> Result(Nil, NotRunning) {
  panic as "commander.cancel is not built"
}
