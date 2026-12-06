//// The Controls page: its rule (`control`), its commander process, its view
//// and the websocket a command rides. Expected values are the rules of the
//// design on the step's issue, written out in each row: the host refuses what
//// `control.sh` refuses (the update lock, the live lock), the page offers a
//// button only where the reading allows the action, an offer is for one tab
//// and one confirm, and the dashboard never ends a script that runs. The ages
//// (the stale age of a fact, an offer's life, the delay between an ask and its
//// confirm, each step's overdue age) are this project's guesses, marked in
//// `control`; the tests fix them so a change is seen. No test runs a real stop,
//// start or podman: the process tests use a fake runner and the edge tests a
//// planted `control.sh` that records its calls.

import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import lustre
import lustre/element
import support/already_there
import support/event_wait
import support/login_clock
import tools/dashboard/commander
import tools/dashboard/control.{
  type Action, type Effect, type Refusal, type State, type Step, Action,
  AlreadyRunning, AlreadyStopped, Ask, Busy, Cancel, Confirm, ContainerChanging,
  ContainerMissing, DatabaseFact, Done, Ended, ExpireOffer, FactNotRead,
  FactTooOld, Failed, Finished, Free, Idle, LiveLockHeld, Lost, MachineFact,
  MachineIsDown, NoOffer, NoReading, NotRun, NotStarted, Offer, OfferExpired,
  OfferTooOld, Offered, Overdue, PlayDatabase, PlayServer, Publish, Refuse,
  Refused, Restart, Run, Running, ServerFact, Standing, Start, Starting, Stop,
  Stopping, TooSoon, Underway, UpdateLockBeingTaken, UpdateRuns, WatchOverdue,
  WorkerDown, YourOffer,
}
import tools/dashboard/controls.{Model}
import tools/dashboard/dashboard_control_support.{type Call, type Rig} as rigs
import tools/dashboard/dashboard_page_support
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/host_reading.{
  type ContainerState, type Reading, ContainerCreated, ContainerExited,
  ContainerMissing as MissingContainer, ContainerRunning, ContainerStopping,
  Database, Fresh, LiveLockClient, LiveLockGone, LiveLockOwnerless, LiveLockRun,
  MachineDown, Never, Reading, Server, Stale, UpdateLockGone,
  UpdateLockOwnerless, UpdateLockRun, Updater,
}
import tools/dashboard/redaction
import tools/dashboard_support
import tools/open_wait
import tools/owned_test

// ---------------------------------------------------------------------------
// The rule
// ---------------------------------------------------------------------------

/// The time every rule row asks at, in the monotonic milliseconds the
/// poller's readings use.
const now = 100_000

const server_stop = Action(Stop, PlayServer)

const server_start = Action(Start, PlayServer)

const server_restart = Action(Restart, PlayServer)

const database_stop = Action(Stop, PlayDatabase)

const database_start = Action(Start, PlayDatabase)

const database_restart = Action(Restart, PlayDatabase)

/// The six actions in the order every offer row lists its results.
const actions = [
  server_stop,
  server_start,
  server_restart,
  database_stop,
  database_start,
  database_restart,
]

/// What `control.sh` is told for each action.
const script_words = [
  "server-stop",
  "server-start",
  "server-restart",
  "database-stop",
  "database-start",
  "database-restart",
]

fn healthy() -> Reading {
  support.fresh(now)
}

fn with_server(
  reading: Reading,
  state: ContainerState,
  ready: Bool,
) -> Reading {
  Reading(
    ..reading,
    server: Fresh(Server(..support.running_server(), state:, ready:), now),
  )
}

fn with_database(
  reading: Reading,
  state: ContainerState,
  ready: Bool,
) -> Reading {
  Reading(..reading, database: Fresh(Database(state:, ready:), now))
}

fn with_updater(reading: Reading, updater: host_reading.Updater) -> Reading {
  Reading(..reading, updater: Fresh(updater, now))
}

fn with_live_lock(reading: Reading, lock: host_reading.LiveLock) -> Reading {
  Reading(..reading, live_lock: Fresh(lock, now))
}

const never_read = "the state script was not run"

/// One reading of the offer table and what each action gives on it: its steps
/// or its refusal.
type Row {
  Row(name: String, reading: Reading, offers: List(Result(List(Step), Refusal)))
}

/// What a healthy reading gives each action.
fn healthy_offers() -> List(Result(List(Step), Refusal)) {
  [
    Ok([control.StopServer]),
    Error(AlreadyRunning(PlayServer)),
    Ok([control.StopServer, control.StartServer]),
    Ok([control.StopServer, control.StopDatabase]),
    Error(AlreadyRunning(PlayDatabase)),
    Ok([
      control.StopServer,
      control.StopDatabase,
      control.StartDatabase,
      control.StartServer,
    ]),
  ]
}

/// What the database gives with the server stopped, created or missing.
fn offers_with_the_server_away(
  server: List(Result(List(Step), Refusal)),
) -> List(Result(List(Step), Refusal)) {
  list.append(server, [
    Ok([control.StopDatabase]),
    Error(AlreadyRunning(PlayDatabase)),
    Ok([control.StopDatabase, control.StartDatabase]),
  ])
}

fn three_of(refusal: Refusal) -> List(Result(List(Step), Refusal)) {
  [Error(refusal), Error(refusal), Error(refusal)]
}

fn server_offers() -> List(Result(List(Step), Refusal)) {
  list.take(healthy_offers(), 3)
}

fn rows() -> List(Row) {
  let unread = support.AllNever(never_read)
  let server_changing = fn(change) {
    [
      Error(ContainerChanging(PlayServer, change)),
      Error(ContainerChanging(PlayServer, change)),
      Error(ContainerChanging(PlayServer, change)),
      Error(ContainerChanging(PlayServer, change)),
      Error(AlreadyRunning(PlayDatabase)),
      Error(ContainerChanging(PlayServer, change)),
    ]
  }
  let server_away = fn(state, word) {
    Row(
      name: "the server's container is " <> word,
      reading: with_server(healthy(), state, False),
      offers: offers_with_the_server_away([
        Error(AlreadyStopped(PlayServer)),
        Ok([control.StartServer]),
        Error(AlreadyStopped(PlayServer)),
      ]),
    )
  }
  let database_away = fn(state, word) {
    Row(
      name: "the database's container is " <> word,
      reading: with_database(healthy(), state, False),
      offers: list.flatten([
        server_offers(),
        [
          Error(AlreadyStopped(PlayDatabase)),
          Ok([control.StartDatabase]),
          Error(AlreadyStopped(PlayDatabase)),
        ],
      ]),
    )
  }
  let updater_held =
    Updater(
      held: True,
      lock: UpdateLockGone(Some(99)),
      last_line: support.last_line,
    )
  [
    Row(
      "the server and the database run and are ready",
      healthy(),
      healthy_offers(),
    ),
    Row(
      "the server runs but has not said its ready line, which counts as starting",
      with_server(healthy(), ContainerRunning, False),
      server_changing(Starting),
    ),
    Row(
      "the database runs but has not said its ready line",
      with_database(healthy(), ContainerRunning, False),
      list.append(
        server_offers(),
        three_of(ContainerChanging(PlayDatabase, Starting)),
      ),
    ),
    Row(
      "the server's container is stopping",
      with_server(healthy(), ContainerStopping, False),
      server_changing(Stopping),
    ),
    server_away(ContainerExited, "exited"),
    server_away(ContainerCreated, "created"),
    Row(
      "the server's container is missing",
      with_server(healthy(), MissingContainer, False),
      offers_with_the_server_away(three_of(ContainerMissing(PlayServer))),
    ),
    database_away(ContainerExited, "exited"),
    database_away(ContainerCreated, "created"),
    Row(
      "the database's container is stopping",
      with_database(healthy(), ContainerStopping, False),
      list.append(
        server_offers(),
        three_of(ContainerChanging(PlayDatabase, Stopping)),
      ),
    ),
    Row(
      "the database's container is missing",
      with_database(healthy(), MissingContainer, False),
      list.append(server_offers(), three_of(ContainerMissing(PlayDatabase))),
    ),
    Row(
      "no fact was ever read",
      support.every_fact(composed_ms: now, freshness: unread),
      list.repeat(Error(FactNotRead(MachineFact, never_read)), 6),
    ),
    Row(
      "the server was never read",
      Reading(..healthy(), server: Never(never_read)),
      list.flatten([
        three_of(FactNotRead(ServerFact, never_read)),
        [
          Error(FactNotRead(ServerFact, never_read)),
          Error(AlreadyRunning(PlayDatabase)),
          Error(FactNotRead(ServerFact, never_read)),
        ],
      ]),
    ),
    Row(
      "the database was never read",
      Reading(..healthy(), database: Never(never_read)),
      list.append(
        server_offers(),
        three_of(FactNotRead(DatabaseFact, never_read)),
      ),
    ),
    Row(
      "the machine is down",
      Reading(..healthy(), machine: Fresh(MachineDown, now)),
      list.repeat(Error(MachineIsDown), 6),
    ),
    Row(
      "the service is held and its update lock's owner is gone",
      with_updater(healthy(), updater_held),
      healthy_offers(),
    ),
    Row(
      "an update runs (its lock is held by a live run)",
      with_updater(
        healthy(),
        Updater(
          held: False,
          lock: UpdateLockRun(4321),
          last_line: support.last_line,
        ),
      ),
      list.repeat(Error(UpdateRuns(4321)), 6),
    ),
    Row(
      "the update lock is being taken (its owner file is not written yet)",
      with_updater(
        healthy(),
        Updater(
          held: False,
          lock: UpdateLockOwnerless,
          last_line: support.last_line,
        ),
      ),
      list.repeat(Error(UpdateLockBeingTaken), 6),
    ),
    Row(
      "a client holds the live lock",
      with_live_lock(
        healthy(),
        LiveLockClient(7, Some("2026-12-06-010101-play")),
      ),
      list.repeat(Error(LiveLockHeld), 6),
    ),
    Row(
      "a run holds the live lock",
      with_live_lock(healthy(), LiveLockRun(8, None)),
      list.repeat(Error(LiveLockHeld), 6),
    ),
    Row(
      "the live lock is being taken",
      with_live_lock(healthy(), LiveLockOwnerless(None, None)),
      list.repeat(Error(LiveLockHeld), 6),
    ),
    Row(
      "the live lock's owner is gone",
      with_live_lock(healthy(), LiveLockGone(Some("client"), Some(9), None)),
      list.repeat(Error(LiveLockHeld), 6),
    ),
  ]
}

/// What `check` gives each of the six actions on the reading, as steps or the
/// refusal.
fn offered(reading: Reading) -> List(Result(List(Step), Refusal)) {
  list.map(actions, fn(action) {
    control.check(Some(reading), now, action)
    |> result.map(fn(plan) {
      assert plan.action == action as "a plan names the action it was asked for"
      plan.steps
    })
  })
}

pub fn the_offer_table_gives_each_action_its_control_script_action_or_its_refusal_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(rows(), fn(row) {
    assert offered(row.reading) == row.offers as row.name
  })
  assert list.map(actions, control.script_action) == script_words
    as "each action is told to control.sh by its word"
  assert control.check(None, now, server_stop) == Error(NoReading)
    as "an ask with no reading at all is refused"
}

pub fn a_database_stop_or_restart_with_the_server_running_names_the_server_stop_first_in_its_plan_test() -> Nil {
  use <- owned_test.run(5000)
  let plan_text = fn(reading: Reading, action) {
    let assert Ok(plan) = control.check(Some(reading), now, action)
      as "the action was not offered"
    control.plan_text(plan)
  }
  let rows = [
    #(
      "a database stop",
      healthy(),
      database_stop,
      "1 stop the server, 2 stop the database",
    ),
    #(
      "a database restart",
      healthy(),
      database_restart,
      "1 stop the server, 2 stop the database, 3 start the database, 4 start the server",
    ),
    #(
      "a server restart",
      healthy(),
      server_restart,
      "1 stop the server, 2 start the server",
    ),
    #("a server stop", healthy(), server_stop, "1 stop the server"),
    #(
      "a database stop with the server exited",
      with_server(healthy(), ContainerExited, False),
      database_stop,
      "1 stop the database",
    ),
    #(
      "a database restart with the server exited",
      with_server(healthy(), ContainerExited, False),
      database_restart,
      "1 stop the database, 2 start the database",
    ),
    #(
      "a database start",
      with_database(healthy(), ContainerExited, False),
      database_start,
      "1 start the database",
    ),
  ]
  list.each(rows, fn(row) {
    assert plan_text(row.1, row.2) == row.3 as row.0
  })
  // The plan names how many players are connected, read from the same
  // reading: none when the connections were never read.
  let assert Ok(plan) = control.check(Some(healthy()), now, database_stop)
  assert plan.players == Some(0)
  let unread = Reading(..healthy(), connections: Never(never_read))
  let assert Ok(plan) = control.check(Some(unread), now, database_stop)
  assert plan.players == None as "connections never read are not a count of 0"
  let counted = Reading(..healthy(), connections: Fresh(3, now))
  let assert Ok(plan) = control.check(Some(counted), now, database_stop)
  assert plan.players == Some(3)
}

pub fn an_ask_with_no_reading_or_one_older_than_the_stale_age_is_refused_from_its_age_and_not_its_label_test() -> Nil {
  use <- owned_test.run(5000)
  let age = host_reading.stale_after_ms
  let read_at = fn(read_ms) {
    Reading(..healthy(), machine: Fresh(host_reading.MachineUp, read_ms))
  }
  let rows = [
    #(
      "a fact labelled stale that is 5000 ms old is still taken",
      Reading(
        ..healthy(),
        machine: Stale(
          host_reading.MachineUp,
          host_reading.NoNewReading,
          now - 5000,
        ),
      ),
      True,
    ),
    #(
      "a fact labelled fresh that is 7000 ms old is refused",
      read_at(now - 7000),
      False,
    ),
    #(
      "a fact one millisecond younger than the age is taken",
      read_at(now - age + 1),
      True,
    ),
    #("a fact exactly as old as the age is refused", read_at(now - age), False),
    #(
      "a fact labelled stale and 7000 ms old is refused",
      Reading(
        ..healthy(),
        machine: Stale(
          host_reading.MachineUp,
          host_reading.NoNewReading,
          now - 7000,
        ),
      ),
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let checked = control.check(Some(row.1), now, server_stop)
    case row.2 {
      True -> {
        assert checked
          == Ok(control.Plan(server_stop, [control.StopServer], Some(0)))
          as row.0
      }
      False -> {
        assert result.is_error(checked) as row.0
      }
    }
  })
  assert control.check(Some(read_at(now - 7000)), now, server_stop)
    == Error(FactTooOld(MachineFact, 7000))
    as "the refusal names the fact and its age"
  // One old fact refuses only the actions that read it.
  let old_server =
    Reading(..healthy(), server: Fresh(support.running_server(), now - 7000))
  assert control.check(Some(old_server), now, server_stop)
    == Error(FactTooOld(ServerFact, 7000))
  assert control.check(Some(old_server), now, database_stop)
    == Error(FactTooOld(ServerFact, 7000))
    as "a database stop reads the server's state too"
  let exited_database = with_database(old_server, ContainerExited, False)
  assert result.is_ok(control.check(Some(exited_database), now, database_start))
    as "a database start reads the database only"
}

// ----- the rule's states

type Tab =
  String

type Ruled =
  #(State(Tab), List(Effect(Tab)))

fn rule(state: State(Tab), input: control.Input(Tab)) -> Ruled {
  control.rule(state, input)
}

fn ask(
  state: State(Tab),
  tab: Tab,
  token: String,
  action: control.Action,
  at: Int,
) -> Ruled {
  rule(state, Ask(tab:, token:, action:, reading: Some(healthy()), now: at))
}

/// A confirm from `tab` at `at`, on a reading the tab read just then.
fn confirm(tab: Tab, token: String, at: Int) -> control.Input(Tab) {
  Confirm(tab:, token:, reading: Some(support.fresh(at)), now: at)
}

/// The state in which `tab` holds an offer of `action` asked at `now`, and
/// the offer's id.
fn offer_of(
  tab: Tab,
  token: String,
  action: control.Action,
) -> #(State(Tab), Int) {
  let #(state, effects) = ask(control.new(), tab, token, action, now)
  let assert [ExpireOffer(offer: id, after_ms: life), Publish] = effects
    as "an ask that is offered sets its timer and tells the tabs"
  assert life == control.offer_life_ms
  let assert Offered(Offer(
    id: held,
    tab: holder,
    token: held_token,
    asked_ms: asked,
    ..,
  )) = state.phase
    as "the ask makes an offer"
  assert held == id
  assert holder == tab
  assert held_token == token
  assert asked == now
  #(state, id)
}

/// The state in which a command of `action` runs, started by `tab`, and its
/// id.
fn command_of(tab: Tab, action: control.Action) -> #(State(Tab), Int) {
  let #(offered, _) = offer_of(tab, "token-1", action)
  let #(state, effects) = rule(offered, confirm(tab, "token-1", now + 1000))
  let assert [
    Run(command: id, action: ran),
    WatchOverdue(command: watched, ..),
    Publish,
  ] = effects
    as "a confirm runs the action, watches its age and tells the tabs"
  assert ran == action
  assert watched == id
  #(state, id)
}

pub fn a_confirm_starts_one_command_with_a_new_id_and_consumes_the_offer_test() -> Nil {
  use <- owned_test.run(5000)
  let #(offered, offer_id) = offer_of("a", "token-1", database_restart)
  let #(running, effects) = rule(offered, confirm("a", "token-1", now + 1000))
  let assert Running(command) = running.phase
    as "a confirm of the offer starts the command"
  let assert Offered(Offer(plan:, ..)) = offered.phase
  assert command.action == database_restart
  assert command.started_ms == now + 1000
  assert command.overdue == False
  assert command.overdue_after_ms == control.overdue_after_ms(plan)
  assert command.id != offer_id as "a command has an id of its own"
  assert effects
    == [
      Run(command.id, database_restart),
      WatchOverdue(command.id, command.overdue_after_ms),
      Publish,
    ]
    as "one run, one watch of its age, one telling of the tabs"
  // The same token again runs nothing and leaves the command as it is.
  let #(again, effects) = rule(running, confirm("a", "token-1", now + 2000))
  assert effects == [Refuse("a", NoOffer)]
  assert again == running
  // After the command ended, the used token is still no offer, and a new offer
  // and its command have ids of their own.
  let #(ended, _) = rule(running, Finished(command.id, 0, "done"))
  let #(after_end, effects) = rule(ended, confirm("a", "token-1", now + 3000))
  assert effects == [Refuse("a", NoOffer)]
  assert after_end == ended
  let #(second_offer, _) = ask(ended, "a", "token-2", server_stop, now + 4000)
  let #(second, _) = rule(second_offer, confirm("a", "token-2", now + 5000))
  let assert Running(next) = second.phase
  assert next.id != command.id
  assert next.id != offer_id
}

pub fn a_confirm_with_no_offer_a_wrong_token_or_another_tabs_is_refused_and_runs_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(offered, _) = offer_of("a", "token-1", server_restart)
  let #(running, _) = command_of("a", server_restart)
  let rows = [
    #("no offer stands", control.new(), confirm("a", "token-1", now + 1000)),
    #("a wrong token", offered, confirm("a", "token-2", now + 1000)),
    #("an empty token", offered, confirm("a", "", now + 1000)),
    #(
      "another tab's confirm of the right token",
      offered,
      confirm("b", "token-1", now + 1000),
    ),
    #(
      "a confirm while a command runs",
      running,
      confirm("a", "token-1", now + 2000),
    ),
    #(
      "another tab's confirm while a command runs",
      running,
      confirm("b", "token-1", now + 2000),
    ),
  ]
  list.each(rows, fn(row) {
    let #(state, effects) = rule(row.1, row.2)
    assert effects == [Refuse(tab_of(row.2), NoOffer)] as row.0
    assert state == row.1 as { row.0 <> ": the state is as it was" }
  })
  // The offer stands after the wrong confirms and its tab can still confirm.
  let #(wrong, _) = rule(offered, confirm("b", "token-1", now + 1000))
  let #(started, effects) = rule(wrong, confirm("a", "token-1", now + 1000))
  assert list.any(effects, fn(effect) {
    case effect {
      Run(..) -> True
      _ -> False
    }
  })
  assert started.phase != wrong.phase
}

/// A reading at confirm: the rows below say how it differs from the ask's.
type Later {
  Later(reading: Option(Reading), at: Int)
}

pub fn a_confirm_on_a_reading_that_no_longer_gives_the_offered_plan_is_refused_runs_nothing_and_drops_the_offer_test() -> Nil {
  use <- owned_test.run(5000)
  let at = now + 1000
  let server_exited = with_server(healthy(), ContainerExited, False)
  let on_the_later = fn(change: fn(Reading) -> Reading) {
    Later(Some(change(support.fresh(at))), at)
  }
  // The expected plans are the scripts': a database stop or restart stops the
  // server first when it runs (`database.sh`), and a stop of a stopped server is
  // refused.
  let rows = [
    #(
      "a database stop offered with the server down, the server started since",
      server_exited,
      database_stop,
      on_the_later(fn(reading) { reading }),
      control.PlanChanged,
    ),
    #(
      "a database restart offered with the server down, the server started since",
      server_exited,
      database_restart,
      on_the_later(fn(reading) { reading }),
      control.PlanChanged,
    ),
    #(
      "a database stop offered with the server running, the server stopped since",
      healthy(),
      database_stop,
      on_the_later(with_server(_, ContainerExited, False)),
      control.PlanChanged,
    ),
    #(
      "a server stop, the server stopped since",
      healthy(),
      server_stop,
      on_the_later(with_server(_, ContainerExited, False)),
      control.OfferNoLongerHolds(AlreadyStopped(PlayServer)),
    ),
    #(
      "a server stop, an update started since",
      healthy(),
      server_stop,
      on_the_later(with_updater(
        _,
        Updater(
          held: False,
          lock: UpdateLockRun(4321),
          last_line: support.last_line,
        ),
      )),
      control.OfferNoLongerHolds(UpdateRuns(4321)),
    ),
    #(
      "a server stop, a live sitting started since",
      healthy(),
      server_stop,
      on_the_later(with_live_lock(_, LiveLockRun(8, None))),
      control.OfferNoLongerHolds(LiveLockHeld),
    ),
    #(
      "a server stop, the machine went down since",
      healthy(),
      server_stop,
      on_the_later(fn(reading) {
        Reading(..reading, machine: Fresh(MachineDown, at))
      }),
      control.OfferNoLongerHolds(MachineIsDown),
    ),
    #(
      "a server stop, the tab holds no reading at its confirm",
      healthy(),
      server_stop,
      Later(None, at),
      control.OfferNoLongerHolds(NoReading),
    ),
    #(
      "a server stop, the tab's reading is 7000 ms old at its confirm",
      healthy(),
      server_stop,
      Later(Some(healthy()), now + 7000),
      control.OfferNoLongerHolds(FactTooOld(MachineFact, 7000)),
    ),
  ]
  list.each(rows, fn(row) {
    let #(offered, _) =
      rule(control.new(), Ask("a", "token-1", row.2, Some(row.1), now))
    let assert Offered(_) = offered.phase
      as { row.0 <> ": the ask was offered" }
    let later = row.3
    let #(refused, effects) =
      rule(
        offered,
        Confirm("a", "token-1", reading: later.reading, now: later.at),
      )
    assert effects == [Refuse("a", row.4), Publish] as row.0
    assert refused.phase == Idle as { row.0 <> ": the offer is dropped" }
    assert refused.last == None as { row.0 <> ": nothing ran" }
    // The token of the dropped offer confirms nothing.
    let #(again, effects) = rule(refused, confirm("a", "token-1", later.at))
    assert effects == [Refuse("a", NoOffer)] as { row.0 <> ": the token again" }
    assert again == refused
  })
  // A confirm on a reading that gives the offered steps runs them, whatever else
  // it says: the plan is its steps, and the player count is shown, not decided
  // on.
  let #(offered, _) = offer_of("a", "token-1", server_stop)
  let counted = Reading(..support.fresh(at), connections: Fresh(3, at))
  let #(started, effects) =
    rule(offered, Confirm("a", "token-1", reading: Some(counted), now: at))
  let assert Running(command) = started.phase
    as "the same steps on another player count run"
  assert list.contains(effects, Run(command.id, server_stop))
}

/// A refusal of a confirm that found the offer no longer holds says that nothing
/// was run and that the person asks again, and a refusal that has a cause of its
/// own says it.
pub fn a_refused_confirm_says_nothing_was_run_and_to_ask_again_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(control.PlanChanged, None),
    #(
      control.OfferNoLongerHolds(FactTooOld(MachineFact, 7000)),
      Some(control.describe_refusal(FactTooOld(MachineFact, 7000))),
    ),
    #(
      control.OfferNoLongerHolds(AlreadyStopped(PlayServer)),
      Some(control.describe_refusal(AlreadyStopped(PlayServer))),
    ),
  ]
  list.each(rows, fn(row) {
    let sentence = control.describe_refusal(row.0)
    assert string.contains(sentence, "Nothing was run") as sentence
    assert string.ends_with(sentence, "Ask again.") as sentence
    case row.1 {
      Some(cause) -> {
        assert string.contains(sentence, cause) as sentence
      }
      None -> Nil
    }
  })
}

fn tab_of(input: control.Input(Tab)) -> Tab {
  case input {
    Confirm(tab:, ..) -> tab
    Ask(tab:, ..) -> tab
    Cancel(tab:) -> tab
    _ -> panic as "the input names no tab"
  }
}

pub fn a_confirm_after_the_offers_life_or_inside_the_minimum_delay_is_refused_and_a_stale_expiry_drops_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  assert control.offer_life_ms == 30_000
    as "the offer's life is the marked guess"
  assert control.minimum_delay_ms == 700
    as "the minimum delay is the marked guess"
  let #(offered, offer_id) = offer_of("a", "token-1", server_stop)
  // Too soon: refused, and the offer stands for a later confirm.
  let #(soon, effects) = rule(offered, confirm("a", "token-1", now + 699))
  assert effects == [Refuse("a", TooSoon)]
  assert soon == offered
  let #(on_time, effects) = rule(soon, confirm("a", "token-1", now + 700))
  assert list.any(effects, fn(effect) { effect == Publish })
  let assert Running(_) = on_time.phase
  let #(last_moment, _) = rule(offered, confirm("a", "token-1", now + 29_999))
  let assert Running(_) = last_moment.phase
  // Past its life by the confirm's own time, with no timer message yet: refused
  // and the offer is dropped.
  let #(late, effects) = rule(offered, confirm("a", "token-1", now + 30_000))
  assert effects == [Refuse("a", OfferTooOld), Publish]
  assert late.phase == Idle
  let #(later, effects) = rule(late, confirm("a", "token-1", now + 30_001))
  assert effects == [Refuse("a", NoOffer)]
  assert later == late
  // A timer for an offer that was replaced drops nothing; the timer of the
  // standing offer drops it; a timer while a command runs does nothing.
  let #(cancelled, _) = rule(offered, Cancel("a"))
  let assert #(replaced, [ExpireOffer(offer: new_id, ..), Publish]) =
    ask(cancelled, "a", "token-2", server_stop, now + 5000)
    as "the new ask was offered with a timer of its own"
  assert new_id != offer_id
  let #(kept, effects) = rule(replaced, OfferExpired(offer_id))
  assert effects == []
  assert kept == replaced
  let #(dropped, effects) = rule(replaced, OfferExpired(new_id))
  assert effects == [Publish]
  assert dropped.phase == Idle
  let #(running, id) = command_of("a", server_stop)
  let #(still, effects) = rule(running, OfferExpired(id))
  assert effects == []
  assert still == running
}

pub fn an_ask_while_a_command_runs_or_another_tab_holds_an_offer_is_refused_as_busy_test() -> Nil {
  use <- owned_test.run(5000)
  let #(running, _) = command_of("a", server_restart)
  let #(offered, _) = offer_of("a", "token-1", server_stop)
  let rows = [
    #("an ask while a command runs, from its tab", running, "a"),
    #("an ask while a command runs, from another tab", running, "b"),
    #("an ask while another tab holds an offer", offered, "b"),
  ]
  list.each(rows, fn(row) {
    let #(state, effects) =
      ask(row.1, row.2, "token-9", database_stop, now + 2000)
    assert effects == [Refuse(row.2, Busy)] as row.0
    assert state == row.1 as { row.0 <> ": the state is as it was" }
  })
  // The offer stands: its tab confirms it after another tab's refused ask.
  let #(after, _) = ask(offered, "b", "token-9", database_stop, now + 2000)
  let #(started, _) = rule(after, confirm("a", "token-1", now + 3000))
  let assert Running(command) = started.phase
  assert command.action == server_stop
  // What each tab is shown of the state.
  let assert Offered(Offer(plan:, ..)) = offered.phase
  assert control.standing(offered, "a")
    == Standing(YourOffer("token-1", plan), None)
  assert control.standing(offered, "b") == Standing(control.AnotherOffer, None)
  assert control.standing(control.new(), "a") == Standing(Free, None)
  let assert Running(command) = running.phase
  assert control.standing(running, "b")
    == Standing(Underway(server_restart, command.overdue_after_ms, False), None)
}

pub fn a_cancel_or_a_new_ask_from_the_same_tab_drops_the_offer_and_runs_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let runs = fn(effects: List(Effect(Tab))) {
    list.any(effects, fn(effect) {
      case effect {
        Run(..) -> True
        _ -> False
      }
    })
  }
  let #(offered, _) = offer_of("a", "token-1", server_stop)
  let #(running, _) = command_of("a", server_stop)
  // A cancel from the offer's tab drops it; from any other tab, with no offer
  // or while a command runs, it changes nothing.
  let #(cancelled, effects) = rule(offered, Cancel("a"))
  assert cancelled.phase == Idle
  assert effects == [Publish]
  let rows = [
    #("a cancel from another tab", offered, "b"),
    #("a cancel with no offer", control.new(), "a"),
    #("a cancel while a command runs", running, "a"),
  ]
  list.each(rows, fn(row) {
    let #(state, effects) = rule(row.1, Cancel(row.2))
    assert state == row.1 as row.0
    assert effects == [] as row.0
  })
  // The cancelled token is no offer.
  let #(_, effects) = rule(cancelled, confirm("a", "token-1", now + 1000))
  assert effects == [Refuse("a", NoOffer)]
  // A new ask from the same tab drops the old offer and makes a new one with a
  // token of its own; the old token confirms nothing.
  let #(second, effects) =
    ask(offered, "a", "token-2", database_restart, now + 1000)
  assert !runs(effects)
  let assert Offered(Offer(token:, plan:, ..)) = second.phase
  assert token == "token-2"
  assert plan.action == database_restart
  let #(old, effects) = rule(second, confirm("a", "token-1", now + 2000))
  assert effects == [Refuse("a", NoOffer)]
  assert old == second
  // A new ask that is refused still drops the old offer.
  let down = Reading(..healthy(), machine: Fresh(MachineDown, now))
  let #(refused, effects) =
    rule(offered, Ask("a", "token-3", server_stop, Some(down), now + 1000))
  assert effects == [Refuse("a", MachineIsDown), Publish]
  assert refused.phase == Idle
  // An ask that is refused with no offer to drop only refuses.
  let #(idle, effects) =
    rule(control.new(), Ask("a", "token-3", server_stop, Some(down), now))
  assert effects == [Refuse("a", MachineIsDown)]
  assert idle == control.new()
}

pub fn a_command_ends_with_its_status_and_last_line_and_a_message_for_another_id_is_ignored_test() -> Nil {
  use <- owned_test.run(5000)
  let reason = "control.sh: an update runs; nothing was done"
  let secret = "password => \"ZZSECRETZZ\""
  let rows = [
    #("exit 0", Finished(0, 0, "all done"), Done),
    #(
      "exit 3, the script refused and did nothing",
      Finished(0, 3, reason),
      Refused(reason),
    ),
    #(
      "another status",
      Finished(0, 1, "stop.sh: the server did not stop"),
      Failed(1, "stop.sh: the server did not stop"),
    ),
    #("a status over 128, a signal", Finished(0, 143, ""), Failed(143, "")),
    #(
      "a line holding the database's password",
      Finished(0, 1, secret),
      Failed(1, redaction.hide_passwords(secret)),
    ),
    #(
      "a script that did not start",
      NotStarted(0, "the script is not executable"),
      NotRun("the script is not executable"),
    ),
    #("a worker that died", WorkerDown(0), Lost),
  ]
  list.each(rows, fn(row) {
    let #(running, id) = command_of("a", database_restart)
    let input = with_id(row.1, id)
    let #(ended, effects) = rule(running, input)
    assert ended.phase == Idle as row.0
    assert ended.last == Some(Ended(database_restart, row.2)) as row.0
    assert effects == [Publish] as row.0
    // A message for another id changes nothing, while the command runs and
    // after it ended.
    let other = with_id(row.1, id + 1000)
    assert rule(running, other) == #(running, []) as { row.0 <> ": another id" }
    assert rule(ended, input) == #(ended, [])
      as { row.0 <> ": the same message again" }
  })
  assert redaction.hide_passwords(secret) != secret
    as "the planted line holds a password the mask changes"
  assert !string.contains(redaction.hide_passwords(secret), "ZZSECRETZZ")
}

/// The input with the command id of the running command.
fn with_id(input: control.Input(Tab), id: Int) -> control.Input(Tab) {
  case input {
    Finished(status:, last_line:, ..) -> Finished(id, status, last_line)
    NotStarted(reason:, ..) -> NotStarted(id, reason)
    WorkerDown(..) -> WorkerDown(id)
    Overdue(..) -> Overdue(id)
    other -> other
  }
}

pub fn an_overdue_notice_for_the_running_command_changes_the_text_and_ends_nothing_and_the_later_result_still_ends_it_test() -> Nil {
  use <- owned_test.run(5000)
  let #(running, id) = command_of("a", database_restart)
  let assert Running(command) = running.phase
  // The marked guesses: each step's age and their sum for a restart.
  assert command.overdue_after_ms == 510_000
  let #(overdue, effects) = rule(running, Overdue(id))
  assert effects == [Publish]
    as "the notice tells the tabs and does nothing else"
  let assert Running(now_overdue) = overdue.phase
  assert now_overdue == control.Command(..command, overdue: True)
  assert control.standing(overdue, "b")
    == Standing(Underway(database_restart, 510_000, True), None)
  // A second notice, one for another id and one after the end change nothing.
  assert rule(overdue, Overdue(id)) == #(overdue, [])
  assert rule(running, Overdue(id + 1000)) == #(running, [])
  // The result still ends the command.
  let #(ended, effects) = rule(overdue, Finished(id, 0, ""))
  assert effects == [Publish]
  assert ended.phase == Idle
  assert ended.last == Some(Ended(database_restart, Done))
  assert rule(ended, Overdue(id)) == #(ended, [])
  assert rule(control.new(), Overdue(id)) == #(control.new(), [])
  // Each step's own age (the marked guesses): a plan is the sum of its steps.
  let ages = [
    #(server_stop, [control.StopServer], 120_000),
    #(server_start, [control.StartServer], 150_000),
    #(server_restart, [control.StopServer, control.StartServer], 270_000),
    #(database_stop, [control.StopDatabase], 90_000),
    #(database_start, [control.StartDatabase], 150_000),
    #(database_stop, [control.StopServer, control.StopDatabase], 210_000),
  ]
  list.each(ages, fn(row) {
    let plan = control.Plan(row.0, row.1, None)
    assert control.overdue_after_ms(plan) == row.2 as string.inspect(row.1)
  })
}

// ---------------------------------------------------------------------------
// The view
// ---------------------------------------------------------------------------

fn model(reading: Reading, standing: control.Standing) -> controls.Model {
  Model(
    reading: Some(reading),
    standing:,
    refusal: None,
    commander: process.new_name("controls_view_test"),
    rejoin: fn() { Nil },
  )
}

fn html_of(model: controls.Model) -> String {
  element.to_string(controls.view(model))
}

const labels = [
  "Stop server",
  "Start server",
  "Restart server",
  "Stop database",
  "Start database",
  "Restart database",
]

fn button_count(html: String, label: String) -> Int {
  dashboard_support.count(html, ">" <> label <> "</button>")
}

pub fn the_controls_card_offers_each_button_only_where_its_action_can_be_offered_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(rows(), fn(row) {
    let html = html_of(model(row.reading, Standing(Free, None)))
    list.zip(labels, row.offers)
    |> list.each(fn(each) {
      let #(label, offer) = each
      let name = row.name <> ", " <> label
      case offer {
        Ok(_) -> {
          assert button_count(html, label) == 1 as name
        }
        Error(refusal) -> {
          assert button_count(html, label) == 0 as name
          assert string.contains(html, control.describe_refusal(refusal))
            as { name <> ": the page says why" }
        }
      }
    })
  })
  // Each refusal has a sentence of its own, and a few name what the reader
  // needs: the update's pid, the starting server.
  let refusals = [
    NoReading,
    FactNotRead(MachineFact, never_read),
    FactTooOld(ServerFact, 7000),
    MachineIsDown,
    UpdateRuns(4321),
    UpdateLockBeingTaken,
    LiveLockHeld,
    ContainerChanging(PlayServer, Starting),
    ContainerChanging(PlayServer, Stopping),
    ContainerChanging(PlayDatabase, Starting),
    ContainerMissing(PlayServer),
    AlreadyRunning(PlayServer),
    AlreadyStopped(PlayDatabase),
    Busy,
    NoOffer,
    OfferTooOld,
    TooSoon,
  ]
  let sentences = list.map(refusals, control.describe_refusal)
  assert list.length(list.unique(sentences)) == list.length(refusals)
    as "each refusal has its own sentence"
  assert string.contains(control.describe_refusal(UpdateRuns(4321)), "4321")
  assert string.contains(
    control.describe_refusal(ContainerChanging(PlayServer, Starting)),
    "starting",
  )
  // The page with no reading offers nothing and says so.
  let none =
    controls.view(
      Model(
        reading: None,
        standing: Standing(Free, None),
        refusal: None,
        commander: process.new_name("controls_view_test"),
        rejoin: fn() { Nil },
      ),
    )
    |> element.to_string
  list.each(labels, fn(label) {
    assert button_count(none, label) == 0
  })
  assert string.contains(none, control.describe_refusal(NoReading))
}

const save_sentence =
  "Stopping the server asks the save of each connected player to finish first; a save that fails is logged and the stop goes on."

const hold_sentence = "The updater leaves the server stopped until a Start."

pub fn after_an_ask_the_view_holds_the_plan_in_words_one_confirm_and_one_cancel_and_no_ask_button_test() -> Nil {
  use <- owned_test.run(5000)
  let reading = Reading(..healthy(), connections: Fresh(3, now))
  let #(state, _) =
    rule(
      control.new(),
      Ask("a", "token-1", database_restart, Some(reading), now),
    )
  let mine = html_of(model(reading, control.standing(state, "a")))
  assert string.contains(
    mine,
    "1 stop the server, 2 stop the database, 3 start the database, 4 start the server",
  )
  assert string.contains(mine, "Players connected: 3")
  assert string.contains(mine, save_sentence)
  assert string.contains(mine, hold_sentence)
  assert button_count(mine, "Confirm") == 1
  assert button_count(mine, "Cancel") == 1
  list.each(labels, fn(label) {
    assert button_count(mine, label) == 0
      as { "no ask button while an offer stands: " <> label }
  })
  // The token is not in the markup.
  assert !string.contains(mine, "token-1")
  // Another tab sees that an offer stands elsewhere, and no button.
  let other = html_of(model(reading, control.standing(state, "b")))
  assert !string.contains(other, "<button")
    as "another tab's page holds no button"
  assert string.contains(other, "another tab")
  // The players are not known when the connections were never read.
  let unread = Reading(..reading, connections: Never(never_read))
  let #(state, _) =
    rule(control.new(), Ask("a", "token-1", server_stop, Some(unread), now))
  let html = html_of(model(unread, control.standing(state, "a")))
  assert string.contains(html, "Players connected: not known")
  // A running command shows its action and no button; an overdue one says so.
  let #(running, id) = command_of("a", server_restart)
  let underway = html_of(model(healthy(), control.standing(running, "a")))
  assert string.contains(underway, "Running: restart the server")
  assert !string.contains(underway, "<button")
  assert !string.contains(underway, "taking longer")
  let #(overdue, _) = rule(running, Overdue(id))
  let late = html_of(model(healthy(), control.standing(overdue, "a")))
  assert string.contains(
    late,
    "taking longer than 270 s; still running on the host",
  )
  assert !string.contains(late, "<button")
}

pub fn the_actions_card_beside_the_tabs_own_offer_asks_to_confirm_or_cancel_and_does_not_say_another_offer_stands_test() -> Nil {
  use <- owned_test.run(5000)
  let reading = healthy()
  let #(state, _) =
    rule(control.new(), Ask("a", "token-1", server_stop, Some(reading), now))
  let busy = control.describe_refusal(Busy)

  // The tab that asked holds the offer itself: its page says what to do with
  // it, not that another offer or command stands.
  let mine = html_of(model(reading, control.standing(state, "a")))
  assert !string.contains(mine, busy)
    as "the tab's own offer is not another offer"
  assert string.contains(mine, "Confirm or cancel the offer first.")

  // Another tab's offer and a running command are what the Busy sentence is for.
  let other = html_of(model(reading, control.standing(state, "b")))
  assert string.contains(other, busy)
  let #(running, _) = command_of("a", server_restart)
  let underway = html_of(model(reading, control.standing(running, "a")))
  assert string.contains(underway, busy)
}

pub fn a_command_that_ran_shows_its_result_its_last_line_as_text_and_the_password_masked_test() -> Nil {
  use <- owned_test.run(5000)
  let reason = "control.sh: an update runs; nothing was done"
  let secret = "password => \"ZZSECRETZZ\""
  let markup = "<b>bold</b> <script>alert(1)</script>"
  let rows = [
    #("exit 0", Finished(0, 0, ""), "restart the server: done"),
    #(
      "exit 3",
      Finished(0, 3, reason),
      "restart the server: refused, nothing was done, try again: " <> reason,
    ),
    #(
      "another status",
      Finished(0, 1, "stop.sh: the server did not stop"),
      "restart the server: failed with status 1: stop.sh: the server did not stop",
    ),
    #(
      "a worker that died",
      WorkerDown(0),
      "restart the server: lost; the host may still be running it",
    ),
    #(
      "a script that did not start",
      NotStarted(0, "the script is not executable"),
      "restart the server: not run: the script is not executable",
    ),
  ]
  list.each(rows, fn(row) {
    let #(running, id) = command_of("a", server_restart)
    let #(ended, _) = rule(running, with_id(row.1, id))
    let html = html_of(model(healthy(), control.standing(ended, "a")))
    assert string.contains(html, row.2) as row.0
  })
  // A line that came from a script is text, never markup, and a password in it
  // is masked before the page holds it.
  let #(running, id) = command_of("a", server_restart)
  let #(ended, _) = rule(running, Finished(id, 1, markup <> " " <> secret))
  let html = html_of(model(healthy(), control.standing(ended, "a")))
  assert !string.contains(html, "<b>") as "a script's line is not markup"
  assert !string.contains(html, "<script>")
  assert string.contains(html, "&lt;b&gt;bold&lt;/b&gt;")
  assert !string.contains(html, "ZZSECRETZZ") as "the password is masked"
  assert string.contains(html, "[hidden]")
  // A refusal a tab was told shows as text, too.
  let refused =
    Model(
      ..model(healthy(), Standing(Free, None)),
      refusal: Some("<i>refused</i>"),
    )
  let html = html_of(refused)
  assert !string.contains(html, "<i>")
  assert string.contains(html, "&lt;i&gt;refused&lt;/i&gt;")
}

// ---------------------------------------------------------------------------
// The commander
// ---------------------------------------------------------------------------

/// A tab of the commander's tests: the process that owns the subject the
/// commander tells, and the subject the test reads what it was told from.
type Watcher {
  Watcher(pid: Pid, told: Subject(commander.Told))
}

/// Joins a tab to the commander as the page's runtime does.
fn join(rig: Rig) -> Watcher {
  join_on(rig.commander)
}

/// Joins a tab to the commander held under this name.
fn join_on(commander: Name(commander.Message)) -> Watcher {
  let seen = process.new_subject()
  let #(pid, subject) = dashboard_page_support.a_page(seen)
  let assert Ok(Nil) = commander.subscribe(commander:, subscriber: subject)
    as "the commander took the tab"
  Watcher(pid:, told: seen)
}

fn told(watcher: Watcher) -> commander.Told {
  open_wait.received(
    from: watcher.told,
    what: "what the commander tells the tab",
  )
}

/// Reads what the watcher is told and checks that it is the running `action`.
fn told_running(watcher: Watcher, action: Action) -> Nil {
  let assert commander.Changed(Standing(Underway(action: running, ..), _)) =
    told(watcher)
    as "the tab was told that its command runs"
  assert running == action
}

fn nothing_held() -> commander.Told {
  commander.Changed(Standing(Free, None))
}

/// `tab` asks for `action` on a reading taken at `at`, the rig's clock at `at`;
/// the tab is told its offer and each of `others` that an offer stands. Gives
/// the offer's token.
fn offered_to(
  rig: Rig,
  tab: Watcher,
  others: List(Watcher),
  action: control.Action,
  at: Int,
) -> String {
  login_clock.set(rig.clock, at)
  let assert Ok(Nil) =
    commander.ask(
      commander: rig.commander,
      tab: tab.pid,
      action:,
      reading: Some(support.fresh(at)),
    )
  let assert commander.Changed(Standing(YourOffer(token:, plan:), _)) =
    told(tab)
    as "the tab that asked is offered the action"
  assert plan.action == action
  list.each(others, fn(other) {
    let assert commander.Changed(Standing(control.AnotherOffer, _)) =
      told(other)
      as "another tab is told that an offer stands"
    Nil
  })
  token
}

/// `tab` confirms its offer with `token`, the rig's clock at `at`.
fn confirmed_by(rig: Rig, tab: Watcher, token: String, at: Int) -> Nil {
  login_clock.set(rig.clock, at)
  let assert Ok(Nil) =
    commander.confirm(
      commander: rig.commander,
      tab: tab.pid,
      token:,
      reading: Some(support.fresh(at)),
    )
    as "the commander took the confirm"
  Nil
}

fn runner_call(rig: Rig) -> Call {
  open_wait.received(from: rig.calls, what: "the runner's call")
}

pub fn a_confirmed_command_runs_control_sh_once_through_the_worker_and_every_tab_is_told_each_state_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  let first = join(rig)
  let second = join(rig)
  assert told(first) == nothing_held()
  assert told(second) == nothing_held()
  let assert Ok(commander_pid) = process.named(rig.commander)

  // A restart of the server: one run of the runner, in a worker that is neither
  // the commander nor the test, and both tabs are told it runs.
  let token = offered_to(rig, first, [second], server_restart, 100_000)
  confirmed_by(rig, first, token, 101_000)
  let underway =
    commander.Changed(Standing(Underway(server_restart, 270_000, False), None))
  assert told(first) == underway
  assert told(second) == underway
  let call = runner_call(rig)
  assert call.action == server_restart
  assert call.worker != commander_pid
  assert call.worker != process.self()
  assert process.is_alive(call.worker)
  call.answer(rigs.finished(output: "line 1\nlast line\n", status: 0))
  let ended = Standing(Free, Some(Ended(server_restart, Done)))
  assert told(first) == commander.Changed(ended)
  assert told(second) == commander.Changed(ended)
  event_wait.until("the command's worker to end", fn() {
    !process.is_alive(call.worker)
  })

  // The next command is the next call: the first confirm ran nothing twice. A
  // command that ends with a status shows the last line of its output.
  let token = offered_to(rig, second, [first], server_stop, 110_000)
  confirmed_by(rig, second, token, 111_000)
  let underway =
    commander.Changed(Standing(
      Underway(server_stop, 120_000, False),
      Some(Ended(server_restart, Done)),
    ))
  assert told(second) == underway
  assert told(first) == underway
  let next_call = runner_call(rig)
  assert next_call.action == server_stop
  next_call.answer(rigs.finished(output: "one\ntwo\n", status: 1))
  let ended = Standing(Free, Some(Ended(server_stop, Failed(1, "two"))))
  assert told(first) == commander.Changed(ended)
  assert told(second) == commander.Changed(ended)
}

pub fn a_command_that_runs_past_its_overdue_age_is_shown_as_overdue_and_its_script_is_never_signalled_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  let first = join(rig)
  let second = join(rig)
  assert told(first) == nothing_held()
  assert told(second) == nothing_held()
  let token = offered_to(rig, first, [second], server_restart, 100_000)
  confirmed_by(rig, first, token, 101_000)
  told_running(first, server_restart)
  told_running(second, server_restart)
  let call = runner_call(rig)

  // The commander armed a timer of the plan's overdue age; it fires.
  let overdue = rigs.armed_after(rig:, after_ms: 270_000)
  overdue()
  let late =
    commander.Changed(Standing(Underway(server_restart, 270_000, True), None))
  assert told(first) == late
  assert told(second) == late

  // The worker that waits for the script is still there: nothing ended or
  // signalled the run, and the script's own end still ends the command.
  assert process.is_alive(call.worker)
  call.answer(rigs.finished(output: "done\n", status: 0))
  let ended = Standing(Free, Some(Ended(server_restart, Done)))
  assert told(first) == commander.Changed(ended)
  assert told(second) == commander.Changed(ended)
}

pub fn a_tab_that_closes_during_a_command_does_not_end_it_and_a_tab_that_opens_sees_it_running_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  let first = join(rig)
  assert told(first) == nothing_held()
  let token = offered_to(rig, first, [], server_restart, 100_000)
  confirmed_by(rig, first, token, 101_000)
  told_running(first, server_restart)
  let call = runner_call(rig)

  // The tab that started the command closes. The command goes on.
  process.kill(first.pid)
  event_wait.until("the closed tab's page to end", fn() {
    !process.is_alive(first.pid)
  })
  assert process.is_alive(call.worker)

  // A tab that opens is told the command runs, and the end when it comes.
  let second = join(rig)
  assert told(second)
    == commander.Changed(Standing(
      Underway(server_restart, 270_000, False),
      None,
    ))
  call.answer(rigs.finished(output: "", status: 0))
  assert told(second)
    == commander.Changed(Standing(Free, Some(Ended(server_restart, Done))))
}

pub fn a_worker_that_dies_during_a_command_ends_it_as_lost_and_the_commander_is_idle_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  let first = join(rig)
  let second = join(rig)
  assert told(first) == nothing_held()
  assert told(second) == nothing_held()
  let token = offered_to(rig, first, [second], server_restart, 100_000)
  confirmed_by(rig, first, token, 101_000)
  told_running(first, server_restart)
  told_running(second, server_restart)
  let call = runner_call(rig)

  process.kill(call.worker)
  let lost = Standing(Free, Some(Ended(server_restart, Lost)))
  assert told(first) == commander.Changed(lost)
  assert told(second) == commander.Changed(lost)

  // The commander is idle: the next ask is offered.
  let _token = offered_to(rig, second, [first], server_stop, 120_000)
  Nil
}

pub fn a_confirm_on_the_tabs_changed_reading_is_refused_to_that_tab_and_the_runner_is_never_called_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  let first = join(rig)
  let second = join(rig)
  assert told(first) == nothing_held()
  assert told(second) == nothing_held()
  // A stop of the database is offered with the server running, so its plan
  // starts with the server's stop. Its tab then holds a reading that says the
  // server is down: the plan the person confirmed no longer holds.
  let token = offered_to(rig, first, [second], database_stop, 100_000)
  login_clock.set(rig.clock, 101_000)
  let server_down = with_server(support.fresh(101_000), ContainerExited, False)
  let assert Ok(Nil) =
    commander.confirm(
      commander: rig.commander,
      tab: first.pid,
      token:,
      reading: Some(server_down),
    )
    as "the commander took the confirm"
  assert told(first) == commander.Refused(control.PlanChanged)
  assert told(first) == nothing_held()
  assert told(second) == nothing_held()

  // Nothing ran: the commander is idle, and the next ask is offered.
  let _token = offered_to(rig, second, [first], server_stop, 110_000)
  already_there.nothing(
    rig.calls,
    because: "a command that ran would have held the commander, and the ask above would have been refused as busy",
  )
}

const not_running_text =
  "The commander is not running. Nothing was asked. Try again in a moment."

pub fn an_ask_while_the_commander_is_away_is_refused_as_not_running_and_not_waited_for_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  let away = process.new_name("controls_test_absent")
  let me = process.self()
  let seen = process.new_subject()

  // Each call to a commander that no process holds answers at once.
  assert commander.ask(
      commander: away,
      tab: me,
      action: server_stop,
      reading: Some(healthy()),
    )
    == Error(commander.NotRunning)
  assert commander.confirm(
      commander: away,
      tab: me,
      token: "token-1",
      reading: Some(healthy()),
    )
    == Error(commander.NotRunning)
  assert commander.cancel(commander: away, tab: me)
    == Error(commander.NotRunning)
  assert commander.subscribe(commander: away, subscriber: seen)
    == Error(commander.NotRunning)

  // A page whose commander is away says so, and asks for nothing.
  let tab = rigs.open_tab_on(poller: rig.poller, commander: away)
  rigs.answer_read(rig)
  dashboard_page_support.read_until(tab.client, "Stop server")
  rigs.click(
    tab,
    rigs.button_path(view: rigs.free_view(), label: "Stop server"),
  )
  dashboard_page_support.read_until(tab.client, not_running_text)
  already_there.nothing(
    rig.calls,
    because: "the rig's commander was never asked, so its runner made no call",
  )
}

pub fn a_tab_opened_while_the_commander_was_away_is_told_by_it_from_its_first_click_after_it_is_back_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  let late = process.new_name("controls_test_late_commander")
  login_clock.set(rig.clock, 100_000)

  // The tab starts while no process holds the commander's name: its join
  // finds nobody.
  let tab = rigs.open_tab_on(poller: rig.poller, commander: late)
  rigs.answer_read(rig)
  dashboard_page_support.read_until(tab.client, "Stop server")

  // The commander comes back, and a second tab that joins it hears the standing
  // each change makes.
  rigs.start_commander(rig:, name: late)
  let other = join_on(late)
  assert told(other) == nothing_held()

  // The first tab asks. The commander publishes its offer to the tabs it knows,
  // the newest first: the second tab's news of it, which comes after the first
  // tab's if the first is known, is the signal that the commander has done so.
  rigs.click(
    tab,
    rigs.button_path(view: rigs.free_view(), label: "Stop server"),
  )
  let assert commander.Changed(Standing(control.AnotherOffer, _)) = told(other)
    as "the second tab is told that an offer stands"

  // The message that the commander could not reach the tab with, sent to the
  // tab's own runtime after that signal, shows in either page. The page the
  // tab showed up to it holds the Confirm button only if the commander told the
  // tab its offer.
  lustre.send(to: tab.runtime, message: lustre.dispatch(controls.Away))
  let shown = dashboard_page_support.read_through(tab.client, not_running_text)
  assert list.any(shown, string.contains(_, "Confirm"))
    as "the tab was told its offer, so it showed the Confirm button"
  already_there.nothing(
    rig.calls,
    because: "no confirm was sent, so no command ran",
  )
}

// ---------------------------------------------------------------------------
// The events a tab sends
// ---------------------------------------------------------------------------

/// The labels of the buttons a healthy reading offers.
const asked_labels = [
  "Stop server",
  "Restart server",
  "Stop database",
  "Restart database",
]

/// The path of the offer's Confirm button; it is the path of no button of the
/// page with nothing held, so a click at it there is not an ask.
fn confirm_path() -> String {
  let confirm =
    rigs.button_path(view: rigs.offered_view(server_stop), label: "Confirm")
  list.each(asked_labels, fn(label) {
    assert rigs.button_path(view: rigs.free_view(), label:) != confirm
      as { "the Confirm button's path is the path of " <> label }
  })
  confirm
}

pub fn a_confirm_event_sent_to_a_fresh_runtime_starts_no_command_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  login_clock.set(rig.clock, 100_000)
  let tab = rigs.open_tab(rig)
  rigs.answer_read(rig)
  dashboard_page_support.read_until(tab.client, "Stop server")

  // A fresh runtime holds no offer. A click at the Confirm button's place, past
  // the minimum delay, starts nothing.
  let stray = confirm_path()
  login_clock.set(rig.clock, 101_000)
  rigs.click(tab, stray)

  // The next ask is the proof: a command that ran would hold the commander, and
  // its ask would be refused as busy, so no Confirm button would be shown.
  rigs.click(
    tab,
    rigs.button_path(view: rigs.free_view(), label: "Stop server"),
  )
  dashboard_page_support.read_until(tab.client, "Confirm")
  already_there.nothing(
    rig.calls,
    because: "a command that ran would have made the ask above busy, and no offer would show",
  )
}

pub fn a_confirm_event_after_the_offer_expired_or_was_cancelled_runs_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  use rig <- rigs.with_rig
  login_clock.set(rig.clock, 100_000)
  let tab = rigs.open_tab(rig)
  rigs.answer_read(rig)
  dashboard_page_support.read_until(tab.client, "Stop server")
  let ask = rigs.button_path(view: rigs.free_view(), label: "Stop server")
  let confirm = confirm_path()
  let cancel =
    rigs.button_path(view: rigs.offered_view(server_stop), label: "Cancel")

  // A cancelled offer: the click of a stale Confirm, past the minimum delay of
  // its ask, runs nothing.
  rigs.click(tab, ask)
  dashboard_page_support.read_until(tab.client, "Confirm")
  let _cancelled_offers_timer =
    rigs.armed_after(rig:, after_ms: control.offer_life_ms)
  rigs.click(tab, cancel)
  dashboard_page_support.read_until(tab.client, "Stop server")
  login_clock.set(rig.clock, 101_000)
  rigs.click(tab, confirm)

  // An expired offer: the commander's timer for the offer's life fires and the
  // page shows the offer gone; the stale Confirm, past the minimum delay of its
  // ask, runs nothing.
  rigs.click(tab, ask)
  dashboard_page_support.read_until(tab.client, "Confirm")
  let expiry = rigs.armed_after(rig:, after_ms: control.offer_life_ms)
  expiry()
  dashboard_page_support.read_until(tab.client, "Stop server")
  login_clock.set(rig.clock, 102_000)
  rigs.click(tab, confirm)

  // The next ask is the proof, as in a fresh runtime: it is offered, so no
  // command ran.
  rigs.click(tab, ask)
  dashboard_page_support.read_until(tab.client, "Confirm")
  already_there.nothing(
    rig.calls,
    because: "a command that ran would have made the ask above busy, and no offer would show",
  )
}
