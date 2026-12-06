//// What the Controls page may do and when: the rule of its commander. Pure: a
//// state and an input in, a new state and the effects to carry out out.
////
//// ```
//// tab ──Ask(token, action, reading, now)──►┐
//// tab ──Confirm(token, now)───────────────►│ rule(state, input)
//// tab ──Cancel────────────────────────────►│   -> state, effects
//// timer ──OfferExpired(id) / Overdue(id)──►│
//// worker ──Finished / NotStarted / WorkerDown(id)─►┘
////
//// Idle ──Ask ok──► Offered ──Confirm in its life──► Running ──result──► Idle
////   ▲                 │ Cancel, a new Ask, its timer, a late Confirm        │
////   └─────────────────┘◄────────────────────────────────────────────────────┘
//// ```
////
//// - An ask is checked against the reading it names (`check`): the reading's
////   age is `now` less the time each fact was read, never its `Fresh` or `Stale`
////   label, which only says how the last read went.
//// - One offer or one command stands at a time. An offer belongs to one tab and
////   one token; a confirm is accepted only from that tab with that token, after
////   `minimum_delay_ms` and before `offer_life_ms`, judged at the confirm's own
////   time and not by a timer's message.
//// - A confirm names the reading its tab holds, and the plan is checked on it
////   again at the confirm's time: a reading that is missing or old, or that now
////   gives other steps, ends the offer and runs nothing, so a command never runs
////   steps the person did not see.
//// - An id is given to each offer and each command, never twice. A message for
////   an id that is not the standing one changes nothing.
//// - The overdue notice only changes what the page says. Nothing ends a command
////   but its own result: `control.sh` is never signalled (see `script`).

import gleam/bit_array
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tools/dashboard/host_reading.{
  type Reading, type Section, ContainerCreated, ContainerExited,
  ContainerMissing as MissingContainer, ContainerRunning, ContainerStopping,
  Fresh, LiveLockFree, MachineDown, Never, Stale, UpdateLockFree, UpdateLockGone,
  UpdateLockOwnerless, UpdateLockRun,
}
import tools/dashboard/redaction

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
  ConnectionsFact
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
  PlanChanged
  OfferNoLongerHolds(reason: Refusal)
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

/// The commander's state: the id the next offer or command takes, what it is
/// doing and the command that ended last.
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
  Confirm(tab: tab, token: String, reading: Option(Reading), now: Int)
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

/// How long an offer stands. A guess: long enough to read a plan, short enough
/// that a forgotten page does not hold a stop for long.
pub const offer_life_ms = 30_000

/// How soon after an ask a confirm is taken. A guess: it only guards a double
/// click; the token and the tab are the safety.
pub const minimum_delay_ms = 700

/// How long a stop of the server may take before it is called overdue. A guess:
/// `stop.sh` waits up to 60 s for the container to stop and then up to 30 s
/// for the ports to be free, 90 s in all, and the age adds 30 s.
const stop_server_ms = 120_000

/// How long a stop of the database may take before it is called overdue. A
/// guess: `database.sh stop` gives the database 60 s to stop (its own guess)
/// and the age adds 30 s.
const stop_database_ms = 90_000

/// How long a start of the database may take before it is called overdue. A
/// guess: `database.sh start` asks Postgres up to 120 times a second apart
/// (`GENESIS_PLAY_POSTGRES_ATTEMPTS` in `lib.sh`), and the age adds 30 s.
const start_database_ms = 150_000

/// How long a start of the server may take before it is called overdue. A
/// guess, the same as the database's: `start.sh` waits for Postgres first.
const start_server_ms = 150_000

/// The commander at rest.
pub fn new() -> State(tab) {
  State(next_id: 1, phase: Idle, last: None)
}

// WORDS -----------------------------------------------------------------------

/// The action's word for `control.sh`.
pub fn script_action(action action: Action) -> String {
  target_word(action.target) <> "-" <> verb_word(action.verb)
}

fn target_word(target: Target) -> String {
  case target {
    PlayServer -> "server"
    PlayDatabase -> "database"
  }
}

fn verb_word(verb: Verb) -> String {
  case verb {
    Stop -> "stop"
    Start -> "start"
    Restart -> "restart"
  }
}

/// The action in words, as the page says it: `restart the server`.
pub fn action_text(action action: Action) -> String {
  verb_word(action.verb) <> " the " <> target_word(action.target)
}

fn step_text(step: Step) -> String {
  case step {
    StopServer -> "stop the server"
    StopDatabase -> "stop the database"
    StartDatabase -> "start the database"
    StartServer -> "start the server"
  }
}

/// The plan's steps in words, numbered in the order they run.
pub fn plan_text(plan plan: Plan) -> String {
  list.index_map(plan.steps, fn(step, index) {
    int.to_string(index + 1) <> " " <> step_text(step)
  })
  |> string.join(", ")
}

/// How long a plan may take before it is called overdue: the sum of its steps'
/// ages.
pub fn overdue_after_ms(plan plan: Plan) -> Int {
  list.fold(plan.steps, 0, fn(total, step) {
    total
    + case step {
      StopServer -> stop_server_ms
      StopDatabase -> stop_database_ms
      StartDatabase -> start_database_ms
      StartServer -> start_server_ms
    }
  })
}

fn fact_text(fact: Fact) -> String {
  case fact {
    MachineFact -> "Podman machine"
    ServerFact -> "play server"
    DatabaseFact -> "play database"
    ConnectionsFact -> "game connections"
    UpdaterFact -> "updater"
    LiveLockFact -> "live lock"
  }
}

fn name_text(target: Target) -> String {
  case target {
    PlayServer -> "play server"
    PlayDatabase -> "play database"
  }
}

/// A refusal in a sentence, in plain text (the page makes the markup safe).
pub fn describe_refusal(refusal refusal: Refusal) -> String {
  case refusal {
    NoReading -> "The host has not been read yet, so no action is offered."
    FactNotRead(fact:, reason:) ->
      "The "
      <> fact_text(fact)
      <> " was not read ("
      <> reason
      <> "), so no action is offered."
    FactTooOld(fact:, age_ms:) ->
      "The "
      <> fact_text(fact)
      <> " was read "
      <> int.to_string(age_ms / 1000)
      <> " s ago, which is too old to act on."
    MachineIsDown ->
      "The Podman machine is down, so nothing can be stopped or started."
    UpdateRuns(pid:) ->
      "An update runs now (process "
      <> int.to_string(pid)
      <> "); wait until it ends."
    UpdateLockBeingTaken ->
      "The update lock is being taken by an update or another command; try again in a moment."
    LiveLockHeld -> "A live sitting holds the live lock; wait until it ends."
    ContainerChanging(target:, change: Starting) ->
      "The " <> name_text(target) <> " is starting; wait until it is ready."
    ContainerChanging(target:, change: Stopping) ->
      "The " <> name_text(target) <> " is stopping; wait until it has stopped."
    ContainerMissing(target:) ->
      "There is no container of the " <> name_text(target) <> " on this host."
    AlreadyRunning(target:) ->
      "The " <> name_text(target) <> " is already running."
    AlreadyStopped(target:) ->
      "The " <> name_text(target) <> " is already stopped."
    Busy -> "Another offer or command stands; wait until it ends."
    NoOffer -> "No offer stands for that confirm; ask again."
    OfferTooOld -> "The offer is too old; ask again."
    TooSoon -> "That confirm came too soon after the ask; click it again."
    PlanChanged ->
      "Nothing was run: the host changed since the offer, so its plan no longer holds. Ask again."
    OfferNoLongerHolds(reason:) ->
      "Nothing was run: the offer no longer holds. "
      <> describe_refusal(reason)
      <> " Ask again."
  }
}

/// A command's end in a sentence, in plain text.
pub fn describe_ended(ended ended: Ended) -> String {
  let action = action_text(ended.action)
  case ended.outcome {
    Done -> action <> ": done"
    Refused(reason:) ->
      action <> ": refused, nothing was done, try again: " <> reason
    Failed(status:, line:) ->
      case line {
        "" -> action <> ": failed with status " <> int.to_string(status)
        _ ->
          action
          <> ": failed with status "
          <> int.to_string(status)
          <> ": "
          <> line
      }
    NotRun(reason:) -> action <> ": not run: " <> reason
    Lost -> action <> ": lost; the host may still be running it"
  }
}

/// The last line of a script's output that holds text: what the page shows of
/// a result. The empty line when there is none.
pub fn last_line(output output: BitArray) -> String {
  case bit_array.to_string(output) {
    Error(Nil) -> "the output is not text"
    Ok(text) ->
      string.split(text, "\n")
      |> list.map(string.trim)
      |> list.filter(fn(line) { line != "" })
      |> list.last
      |> result.unwrap("")
  }
}

// THE CHECK -------------------------------------------------------------------

/// Whether the action may be offered on this reading at `now`, and its plan.
/// The reading is taken only while each fact it reads is younger than
/// `host_reading.stale_after_ms`.
pub fn check(
  reading reading: Option(Reading),
  now now: Int,
  action action: Action,
) -> Result(Plan, Refusal) {
  use reading <- result.try(option.to_result(reading, NoReading))
  use machine <- result.try(read_fact(reading.machine, MachineFact, now))
  use <- bool.guard(machine == MachineDown, Error(MachineIsDown))
  use updater <- result.try(read_fact(reading.updater, UpdaterFact, now))
  use _ <- result.try(update_lock_is_free(updater.lock))
  use live_lock <- result.try(read_fact(reading.live_lock, LiveLockFact, now))
  use <- bool.guard(live_lock != LiveLockFree, Error(LiveLockHeld))
  use steps <- result.map(steps_of(reading, now, action))
  let players =
    read_fact(reading.connections, ConnectionsFact, now)
    |> option.from_result
  Plan(action:, steps:, players:)
}

/// The fact's value, when it was read less than the stale age before `now`.
fn read_fact(section: Section(a), fact: Fact, now: Int) -> Result(a, Refusal) {
  case section {
    Never(reason:) -> Error(FactNotRead(fact:, reason:))
    Fresh(value:, read_ms:) | Stale(value:, read_ms:, ..) -> {
      let age_ms = now - read_ms
      case age_ms >= host_reading.stale_after_ms {
        True -> Error(FactTooOld(fact:, age_ms:))
        False -> Ok(value)
      }
    }
  }
}

fn update_lock_is_free(lock: host_reading.UpdateLock) -> Result(Nil, Refusal) {
  case lock {
    UpdateLockFree | UpdateLockGone(_) -> Ok(Nil)
    UpdateLockRun(pid:) -> Error(UpdateRuns(pid))
    UpdateLockOwnerless -> Error(UpdateLockBeingTaken)
  }
}

/// What a container is doing, for the check. A container that runs but has not
/// said its ready line counts as starting: the reading has no other starting
/// state.
type Unit {
  Up
  Down
  Changing(Change)
  Absent
}

fn unit_of(state: host_reading.ContainerState, ready: Bool) -> Unit {
  case state, ready {
    ContainerRunning, True -> Up
    ContainerRunning, False -> Changing(Starting)
    ContainerStopping, _ -> Changing(Stopping)
    ContainerExited, _ | ContainerCreated, _ -> Down
    MissingContainer, _ -> Absent
  }
}

/// The steps of the action, or why there are none.
fn steps_of(
  reading: Reading,
  now: Int,
  action: Action,
) -> Result(List(Step), Refusal) {
  case action.target {
    PlayServer -> {
      use server <- result.try(read_fact(reading.server, ServerFact, now))
      server_steps(action.verb, unit_of(server.state, server.ready))
    }
    PlayDatabase ->
      case action.verb {
        Start -> {
          use database <- result.try(read_fact(
            reading.database,
            DatabaseFact,
            now,
          ))
          database_start_steps(unit_of(database.state, database.ready))
        }
        Stop | Restart -> {
          use server <- result.try(read_fact(reading.server, ServerFact, now))
          use database <- result.try(read_fact(
            reading.database,
            DatabaseFact,
            now,
          ))
          database_stop_steps(
            action.verb,
            unit_of(server.state, server.ready),
            unit_of(database.state, database.ready),
          )
        }
      }
  }
}

fn server_steps(verb: Verb, server: Unit) -> Result(List(Step), Refusal) {
  case verb, server {
    _, Changing(change) -> Error(ContainerChanging(PlayServer, change))
    _, Absent -> Error(ContainerMissing(PlayServer))
    Stop, Up -> Ok([StopServer])
    Restart, Up -> Ok([StopServer, StartServer])
    Start, Down -> Ok([StartServer])
    Start, Up -> Error(AlreadyRunning(PlayServer))
    Stop, Down | Restart, Down -> Error(AlreadyStopped(PlayServer))
  }
}

fn database_start_steps(database: Unit) -> Result(List(Step), Refusal) {
  case database {
    Down -> Ok([StartDatabase])
    Up -> Error(AlreadyRunning(PlayDatabase))
    Changing(change) -> Error(ContainerChanging(PlayDatabase, change))
    Absent -> Error(ContainerMissing(PlayDatabase))
  }
}

/// A stop or restart of the database stops the server first when it runs, and
/// a restart starts it again. A server that is not there or is stopped is left
/// as it is.
fn database_stop_steps(
  verb: Verb,
  server: Unit,
  database: Unit,
) -> Result(List(Step), Refusal) {
  use server_runs <- result.try(case server {
    Up -> Ok(True)
    Down | Absent -> Ok(False)
    Changing(change) -> Error(ContainerChanging(PlayServer, change))
  })
  use _ <- result.try(case database {
    Up -> Ok(Nil)
    Down -> Error(AlreadyStopped(PlayDatabase))
    Changing(change) -> Error(ContainerChanging(PlayDatabase, change))
    Absent -> Error(ContainerMissing(PlayDatabase))
  })
  let stop_server = case server_runs {
    True -> [StopServer]
    False -> []
  }
  let start_server = case verb, server_runs {
    Restart, True -> [StartServer]
    _, _ -> []
  }
  let database_steps = case verb {
    Restart -> [StopDatabase, StartDatabase]
    Stop | Start -> [StopDatabase]
  }
  Ok(list.flatten([stop_server, database_steps, start_server]))
}

// THE RULE --------------------------------------------------------------------

/// Decides what an input does.
pub fn rule(
  state state: State(tab),
  input input: Input(tab),
) -> #(State(tab), List(Effect(tab))) {
  case input {
    Ask(tab:, token:, action:, reading:, now:) ->
      ask(state, tab, token, action, reading, now)
    Confirm(tab:, token:, reading:, now:) ->
      confirm(state, tab, token, reading, now)
    Cancel(tab:) -> cancel(state, tab)
    OfferExpired(offer:) -> expire(state, offer)
    Overdue(command:) -> overdue(state, command)
    Finished(command:, status:, last_line:) ->
      end_command(state, command, outcome_of(status, last_line))
    NotStarted(command:, reason:) ->
      end_command(state, command, NotRun(redaction.hide_passwords(reason)))
    WorkerDown(command:) -> end_command(state, command, Lost)
  }
}

/// A status of `control.sh` as an outcome: 0 is done, 3 is its refusal (nothing
/// was done), anything else a failure. A line of a script passes the mask for
/// passwords before it is held.
fn outcome_of(status: Int, last_line: String) -> Outcome {
  case status {
    0 -> Done
    3 -> Refused(redaction.hide_passwords(last_line))
    _ -> Failed(status, redaction.hide_passwords(last_line))
  }
}

fn ask(
  state: State(tab),
  tab: tab,
  token: String,
  action: Action,
  reading: Option(Reading),
  now: Int,
) -> #(State(tab), List(Effect(tab))) {
  case state.phase {
    Running(_) -> #(state, [Refuse(tab, Busy)])
    Offered(offer) if offer.tab != tab -> #(state, [Refuse(tab, Busy)])
    // The tab's own offer is dropped by its new ask, offered again or not.
    Offered(_) ->
      offer(State(..state, phase: Idle), True, tab, token, action, reading, now)
    Idle -> offer(state, False, tab, token, action, reading, now)
  }
}

fn offer(
  state: State(tab),
  dropped: Bool,
  tab: tab,
  token: String,
  action: Action,
  reading: Option(Reading),
  now: Int,
) -> #(State(tab), List(Effect(tab))) {
  case check(reading, now, action) {
    Ok(plan) -> {
      let id = state.next_id
      let offer = Offer(id:, tab:, token:, plan:, asked_ms: now)
      #(State(..state, next_id: id + 1, phase: Offered(offer)), [
        ExpireOffer(offer: id, after_ms: offer_life_ms),
        Publish,
      ])
    }
    Error(refusal) ->
      case dropped {
        True -> #(state, [Refuse(tab, refusal), Publish])
        False -> #(state, [Refuse(tab, refusal)])
      }
  }
}

/// A confirm of the offer's tab and token starts the command only when the offer
/// stands, is not too new or too old, and still gives the same steps on the
/// reading the tab holds at the confirm. Any other confirm that names the offer
/// ends it and runs nothing.
fn confirm(
  state: State(tab),
  tab: tab,
  token: String,
  reading: Option(Reading),
  now: Int,
) -> #(State(tab), List(Effect(tab))) {
  case state.phase {
    Offered(offer) if offer.tab == tab && offer.token == token -> {
      let age_ms = now - offer.asked_ms
      case age_ms < minimum_delay_ms, age_ms >= offer_life_ms {
        True, _ -> #(state, [Refuse(tab, TooSoon)])
        False, True -> dropped(state, tab, OfferTooOld)
        False, False ->
          case offer_still_holds(offer.plan, reading, now) {
            Ok(Nil) -> start_command(state, offer, now)
            Error(refusal) -> dropped(state, tab, refusal)
          }
      }
    }
    _ -> #(state, [Refuse(tab, NoOffer)])
  }
}

/// The offer's plan is held while the reading at the confirm, checked as an ask
/// is, gives the same steps. The players' count is shown and does not decide.
fn offer_still_holds(
  plan: Plan,
  reading: Option(Reading),
  now: Int,
) -> Result(Nil, Refusal) {
  case check(reading, now, plan.action) {
    Ok(checked) if checked.steps == plan.steps -> Ok(Nil)
    Ok(_) -> Error(PlanChanged)
    Error(reason) -> Error(OfferNoLongerHolds(reason))
  }
}

/// The offer ends and the tab is told why its confirm ran nothing.
fn dropped(
  state: State(tab),
  tab: tab,
  refusal: Refusal,
) -> #(State(tab), List(Effect(tab))) {
  #(State(..state, phase: Idle), [Refuse(tab, refusal), Publish])
}

/// The offer is consumed in the same step that starts its command, under an id
/// of its own.
fn start_command(
  state: State(tab),
  offer: Offer(tab),
  now: Int,
) -> #(State(tab), List(Effect(tab))) {
  let id = state.next_id
  let action = offer.plan.action
  let after_ms = overdue_after_ms(offer.plan)
  let command =
    Command(
      id:,
      action:,
      started_ms: now,
      overdue_after_ms: after_ms,
      overdue: False,
    )
  #(State(..state, next_id: id + 1, phase: Running(command)), [
    Run(command: id, action:),
    WatchOverdue(command: id, after_ms:),
    Publish,
  ])
}

fn cancel(state: State(tab), tab: tab) -> #(State(tab), List(Effect(tab))) {
  case state.phase {
    Offered(offer) if offer.tab == tab -> #(State(..state, phase: Idle), [
      Publish,
    ])
    _ -> #(state, [])
  }
}

/// A timer's message drops the offer it was set for, and no other.
fn expire(state: State(tab), id: Int) -> #(State(tab), List(Effect(tab))) {
  case state.phase {
    Offered(offer) if offer.id == id -> #(State(..state, phase: Idle), [
      Publish,
    ])
    _ -> #(state, [])
  }
}

/// The overdue notice changes what the page says, once, and nothing else.
fn overdue(state: State(tab), id: Int) -> #(State(tab), List(Effect(tab))) {
  case state.phase {
    Running(command) if command.id == id && !command.overdue -> #(
      State(..state, phase: Running(Command(..command, overdue: True))),
      [Publish],
    )
    _ -> #(state, [])
  }
}

fn end_command(
  state: State(tab),
  id: Int,
  outcome: Outcome,
) -> #(State(tab), List(Effect(tab))) {
  case state.phase {
    Running(command) if command.id == id -> #(
      State(..state, phase: Idle, last: Some(Ended(command.action, outcome))),
      [Publish],
    )
    _ -> #(state, [])
  }
}

/// What `tab` is shown of the state.
pub fn standing(state state: State(tab), tab tab: tab) -> Standing {
  let held = case state.phase {
    Idle -> Free
    Offered(offer) if offer.tab == tab -> YourOffer(offer.token, offer.plan)
    Offered(_) -> AnotherOffer
    Running(command) ->
      Underway(command.action, command.overdue_after_ms, command.overdue)
  }
  Standing(held:, last: state.last)
}
