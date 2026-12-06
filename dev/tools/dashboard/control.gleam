//// What the Controls page may do and when: the rule of its commander. Pure: a
//// state and an input in, a new state and the effects to carry out out.

import gleam/option.{type Option}
import tools/dashboard/host_reading.{type Reading}

/// What an action is done to.
pub type Target {
  PlayServer
  PlayDatabase
}

/// What is done to it.
pub type Verb {
  Stop
  Start
  Restart
}

/// One of the six actions of `control.sh`.
pub type Action {
  Action(verb: Verb, target: Target)
}

/// One step of a plan, in the order `control.sh` runs them.
pub type Step {
  StopServer
  StopDatabase
  StartDatabase
  StartServer
}

/// What an offer shows before it is confirmed: the action, its steps and how
/// many players are connected (none when the reading does not say).
pub type Plan {
  Plan(action: Action, steps: List(Step), players: Option(Int))
}

/// A fact the check reads.
pub type Fact {
  MachineFact
  ServerFact
  DatabaseFact
  UpdaterFact
  LiveLockFact
}

/// What a container is doing that keeps it from being stopped or started.
pub type Change {
  Stopping
  Starting
}

/// Why an ask or a confirm was refused.
pub type Refusal {
  NoReading
  FactNotRead(fact: Fact, reason: String)
  FactTooOld(fact: Fact, age_ms: Int)
  MachineIsDown
  UpdateRuns(pid: Int)
  UpdateLockBeingTaken
  LiveLockHeld
  ContainerChanging(target: Target, change: Change)
  ContainerMissing(target: Target)
  AlreadyRunning(target: Target)
  AlreadyStopped(target: Target)
  Busy
  NoOffer
  OfferTooOld
  TooSoon
}

/// An offer made to one tab.
pub type Offer(tab) {
  Offer(id: Int, tab: tab, token: String, plan: Plan, asked_ms: Int)
}

/// A command that runs.
pub type Command {
  Command(
    id: Int,
    action: Action,
    started_ms: Int,
    overdue_after_ms: Int,
    overdue: Bool,
  )
}

/// How a command ended.
pub type Outcome {
  Done
  Refused(reason: String)
  Failed(status: Int, line: String)
  NotRun(reason: String)
  Lost
}

/// The command that ended last and how.
pub type Ended {
  Ended(action: Action, outcome: Outcome)
}

/// What the commander is doing.
pub type Phase(tab) {
  Idle
  Offered(offer: Offer(tab))
  Running(command: Command)
}

/// The commander's state.
pub type State(tab) {
  State(next_id: Int, phase: Phase(tab), last: Option(Ended))
}

/// What the commander is told.
pub type Input(tab) {
  Ask(
    tab: tab,
    token: String,
    action: Action,
    reading: Option(Reading),
    now: Int,
  )
  Confirm(tab: tab, token: String, now: Int)
  Cancel(tab: tab)
  OfferExpired(offer: Int)
  Overdue(command: Int)
  Finished(command: Int, status: Int, last_line: String)
  NotStarted(command: Int, reason: String)
  WorkerDown(command: Int)
}

/// What the commander does.
pub type Effect(tab) {
  Run(command: Int, action: Action)
  ExpireOffer(offer: Int, after_ms: Int)
  WatchOverdue(command: Int, after_ms: Int)
  Publish
  Refuse(tab: tab, refusal: Refusal)
}

/// What one tab is shown.
pub type Held {
  Free
  YourOffer(token: String, plan: Plan)
  AnotherOffer
  Underway(action: Action, overdue_after_ms: Int, overdue: Bool)
}

/// What a tab is shown of the commander: what it holds and the last result.
pub type Standing {
  Standing(held: Held, last: Option(Ended))
}

/// How long an offer stands.
pub const offer_life_ms = 30_000

/// How soon after an ask a confirm is taken.
pub const minimum_delay_ms = 700

/// The commander at rest.
pub fn new() -> State(tab) {
  panic as "control.new is not built"
}

/// The action's word for `control.sh`.
pub fn script_action(action _action: Action) -> String {
  panic as "control.script_action is not built"
}

/// The plan's steps in words.
pub fn plan_text(plan _plan: Plan) -> String {
  panic as "control.plan_text is not built"
}

/// How long a plan may take before it is called overdue.
pub fn overdue_after_ms(plan _plan: Plan) -> Int {
  panic as "control.overdue_after_ms is not built"
}

/// Whether the action may be offered on this reading at `now`, and its plan.
pub fn check(
  reading _reading: Option(Reading),
  now _now: Int,
  action _action: Action,
) -> Result(Plan, Refusal) {
  panic as "control.check is not built"
}

/// A refusal in a sentence.
pub fn describe_refusal(refusal _refusal: Refusal) -> String {
  panic as "control.describe_refusal is not built"
}

/// A command's end in a sentence.
pub fn describe_ended(ended _ended: Ended) -> String {
  panic as "control.describe_ended is not built"
}

/// Decides what an input does.
pub fn rule(
  state _state: State(tab),
  input _input: Input(tab),
) -> #(State(tab), List(Effect(tab))) {
  panic as "control.rule is not built"
}

/// What `tab` is shown of the state.
pub fn standing(state _state: State(tab), tab _tab: tab) -> Standing {
  panic as "control.standing is not built"
}
