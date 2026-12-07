//// What the looker's tests share: stand-in maps (real processes that take a `Look` as a map's
//// service does and answer it from the test's data), a listing the test sets, a clock the test
//// moves, and the looker's settings with the three seams a test drives by hand: the next tick,
//// the clock, and the deadline of a wait. A stand-in stands for a process, not for the client's
//// behaviour: what a map answers is tested in `map_look_test`, and the real Maps and a real map
//// are used in `looker_world_test`.
////
//// The platform level may not name a map's messages (`health.Target`), so the translation from
//// a map's answer to the looker's `Outcome` lives here, for the stand-ins and for the registry's
//// `RunningMap`. The map's process hands over a function that makes it, and the looker calls it.
////
//// ```
//// test ── list ──▶ feed ◀── ask_running (the looker's seam, in the looker)
//// test ── Tick ──▶ looker ── Look ──▶ stand-in ── reply (in the stand-in) ──▶ looker
//// looker ── schedule seam ──▶ test (the next tick is asked for after the write)
//// looker ── deadline seam ──▶ test ── fire ──▶ looker (a wait ends only when the test says)
//// ```

import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{
  type MapLook, type SpawnLookState, MapLook, PlayerLook, SpawnFailed, SpawnLive,
  SpawnLook, SpawnReleasing, SpawnRespawning, SpawnRetiring,
  SpawnWaitingForRestart,
} as map_message
import genesis_prime/map/registry.{type RunningMap}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/health/health.{
  type Counters, type Deadline, type LookSettings, type Target, type Tick,
  LookSettings, Target, Tick,
}
import genesis_prime/platform/health/look.{type Look, type Outcome}
import genesis_prime/platform/health/looker
import genesis_prime/platform/service/service.{type Call}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/otp/actor
import gleam/result
import gleam/string
import root/ask_support
import simplifile
import support/already_there
import support/event_wait
import support/mailbox_support
import support/number_support
import support/place_support
import tools/open_wait

/// The zone every stand-in's players and spawns stand in.
const zone = 7

/// A stand-in map: the process, which map and run it stands for, the subject a `Look` is sent
/// through (the one a registry listing gives), and where it notes each `Look` it takes.
pub type Standin {
  Standin(
    pid: Pid,
    map: MapId,
    incarnation: Int,
    subject: Subject(Call(map_message.Message, map_message.Outgoing)),
    /// The ordinal of each `Look` the stand-in took, in the order taken, sent before it replies.
    seen: Subject(Int),
  )
}

/// A stand-in of the map `map` as run `incarnation`. It answers its `nth` `Look` with `nth`
/// players and one spawn in each state a spawn is in (`answer` says what the looker must make
/// of it), so two answers of one stand-in differ, and every state's word is carried. It ends
/// with the test, and a test may kill it.
pub fn standin(map map: MapId, incarnation incarnation: Int) -> Standin {
  started_standin(map:, incarnation:, answering: fn(nth) {
    map_message.Looked(map_look(map:, incarnation:, nth:))
  })
}

/// A stand-in as `standin` is, that answers each `Look` with something that is no look, as a map
/// that does not do what it was asked.
pub fn confused_standin(
  map map: MapId,
  incarnation incarnation: Int,
) -> Standin {
  started_standin(map:, incarnation:, answering: fn(_nth) {
    map_message.Summoned(unit_id: 1)
  })
}

/// A stand-in as `standin` is, that answers each `Look` with no player and the spawns
/// `spawn_ids` names, in that order and each live, so a test can have a map answer in an order
/// of its own. A spawn of number `n` stands at x `100.0 * n`, as in the answers of `standin`.
pub fn standin_with_spawns(
  map map: MapId,
  incarnation incarnation: Int,
  spawn_ids spawn_ids: List(Int),
) -> Standin {
  started_standin(map:, incarnation:, answering: fn(_nth) {
    map_message.Looked(MapLook(
      map:,
      incarnation:,
      players: [],
      spawns: list.map(spawn_ids, fn(number) {
        SpawnLook(
          spawn: SpawnId(number),
          place: place(map:, x: spawn_x(number), y: spawn_y, z: 0.0),
          state: SpawnLive,
        )
      }),
    ))
  })
}

fn started_standin(
  map map: MapId,
  incarnation incarnation: Int,
  answering answering: fn(Int) -> map_message.Outgoing,
) -> Standin {
  let seen = process.new_subject()
  let assert Ok(started) =
    actor.new(0)
    |> actor.on_message(fn(taken, call) {
      case call {
        service.Call(message: map_message.Look, reply:) -> {
          let nth = taken + 1
          process.send(seen, nth)
          reply(answering(nth))
          actor.continue(nth)
        }
        _ -> actor.continue(taken)
      }
    })
    |> actor.start
    as "the stand-in map starts"
  // A test kills a stand-in; the link would take the test with it.
  process.unlink(started.pid)
  ask_support.guard_with(started.pid, fn() { process.kill(started.pid) })
  Standin(pid: started.pid, map:, incarnation:, subject: started.data, seen:)
}

fn map_look(
  map map: MapId,
  incarnation incarnation: Int,
  nth nth: Int,
) -> MapLook {
  MapLook(
    map:,
    incarnation:,
    players: list.map(number_support.counting(from: 1, count: nth), fn(number) {
      PlayerLook(
        address: unit_address.issue(map:, incarnation:, number:, rank: number),
        place: place(map:, x: player_x(number), y: player_y, z: 0.0),
      )
    }),
    spawns: list.map(states, fn(row) {
      let #(number, state, _word) = row
      SpawnLook(
        spawn: SpawnId(number),
        place: place(map:, x: spawn_x(number), y: spawn_y, z: 0.0),
        state:,
      )
    }),
  )
}

fn place(map map: MapId, x x: Float, y y: Float, z z: Float) -> Place {
  place_support.at(world_id: map.world_id, world_zone_id: zone, x:, y:, z:)
}

/// What the looker must write of a stand-in's `nth` answer: `nth` players, numbered from 1,
/// and the six spawns, one in each state.
pub fn answer(incarnation incarnation: Int, nth nth: Int) -> Outcome {
  look.Answered(
    incarnation:,
    players: list.map(number_support.counting(from: 1, count: nth), fn(number) {
      look.Player(
        number:,
        rank: number,
        zone:,
        x: player_x(number),
        y: player_y,
        z: 0.0,
      )
    }),
    spawns: list.map(states, fn(row) {
      let #(number, _state, word) = row
      look.Spawn(
        id: number,
        zone:,
        x: spawn_x(number),
        y: spawn_y,
        z: 0.0,
        state: word,
      )
    }),
  )
}

/// How many spawns an answer holds.
pub const spawns_in_an_answer = 6

const player_y = 5.0

const spawn_y = 7.0

fn player_x(number: Int) -> Float {
  10.0 *. int.to_float(number)
}

fn spawn_x(number: Int) -> Float {
  100.0 *. int.to_float(number)
}

/// The six states of a spawn the map's look carries and the word the look file gives each.
const states = [
  #(1, SpawnLive, look.Live),
  #(2, SpawnRetiring, look.Retiring),
  #(3, SpawnRespawning, look.Respawning),
  #(4, SpawnReleasing, look.Releasing),
  #(5, SpawnWaitingForRestart, look.WaitingForRestart),
  #(6, SpawnFailed, look.Failed),
]

// ── The translation from a map's answer ─────────────────────────────────────

/// A stand-in as the looker is given a running map.
pub fn target_of(standin: Standin) -> Target {
  asking(
    map: standin.map,
    incarnation: standin.incarnation,
    subject: standin.subject,
  )
}

/// A running map of the registry as the looker is given it.
pub fn target_of_running(running: RunningMap) -> Target {
  asking(
    map: running.map,
    incarnation: running.process.incarnation,
    subject: running.process.subject,
  )
}

fn asking(
  map map: MapId,
  incarnation incarnation: Int,
  subject subject: Subject(Call(map_message.Message, map_message.Outgoing)),
) -> Target {
  Target(map:, incarnation:, ask: fn(reply) {
    service.call_subject(
      subject:,
      message: map_message.Look,
      reply: fn(outgoing) { reply(fn() { outcome_of_answer(outgoing) }) },
    )
    |> result.try(fn(sent) {
      case sent {
        service.ToService(pid:) | service.ToWorker(pid:) -> Ok(pid)
        service.NoReplyInTime -> Error(Nil)
      }
    })
  })
}

/// What the adapter panics with when a `Look` is answered with something that is no look.
pub const no_look_panic = "a Look was answered with something that is no look"

/// The looker's `Outcome` of a map's answer to a `Look`, made in the looker.
fn outcome_of_answer(outgoing: map_message.Outgoing) -> Outcome {
  case outgoing {
    map_message.Looked(map_look) -> outcome_of(map_look)
    _other -> panic as no_look_panic
  }
}

fn outcome_of(map_look: MapLook) -> Outcome {
  look.Answered(
    incarnation: map_look.incarnation,
    players: list.map(map_look.players, fn(player) {
      look.Player(
        number: unit_address.number(player.address),
        rank: unit_address.rank(player.address),
        zone: start_place.world_zone_id(player.place),
        x: start_place.x(player.place),
        y: start_place.y(player.place),
        z: start_place.z(player.place),
      )
    }),
    spawns: list.map(map_look.spawns, fn(spawn) {
      let SpawnId(id) = spawn.spawn
      look.Spawn(
        id:,
        zone: start_place.world_zone_id(spawn.place),
        x: start_place.x(spawn.place),
        y: start_place.y(spawn.place),
        z: start_place.z(spawn.place),
        state: spawn_state_of(spawn.state),
      )
    }),
  )
}

fn spawn_state_of(state: SpawnLookState) -> look.SpawnState {
  case state {
    SpawnLive -> look.Live
    SpawnRetiring -> look.Retiring
    SpawnRespawning -> look.Respawning
    SpawnReleasing -> look.Releasing
    SpawnWaitingForRestart -> look.WaitingForRestart
    SpawnFailed -> look.Failed
  }
}

// ── The listing and the clock ───────────────────────────────────────────────

type FeedMessage {
  Put(Result(List(Standin), Nil))
  Current(Subject(Result(List(Standin), Nil)))
}

/// The listing the next tick takes: the stand-ins the registry would list, or no list.
pub opaque type Feed {
  Feed(subject: Subject(FeedMessage), pid: Pid)
}

fn new_feed() -> Feed {
  let assert Ok(started) =
    actor.new(Ok([]))
    |> actor.on_message(fn(held, message) {
      case message {
        Put(listing) -> actor.continue(listing)
        Current(reply) -> {
          process.send(reply, held)
          actor.continue(held)
        }
      }
    })
    |> actor.start
    as "the listing feed starts"
  process.unlink(started.pid)
  ask_support.guard_with(started.pid, fn() { process.kill(started.pid) })
  Feed(subject: started.data, pid: started.pid)
}

type ClockMessage {
  Read(Subject(Int))
  Set(Int)
  Advance(Int)
}

/// A clock the test moves: it reads the same until the test sets it or a listing moves it.
pub opaque type Clock {
  Clock(subject: Subject(ClockMessage))
}

/// The time every rig's clock starts at, in milliseconds.
pub const clock_starts_at = 1000

/// How far each listing moves the rig's clock, in milliseconds.
pub const listing_takes = 100

fn new_clock() -> Clock {
  let assert Ok(started) =
    actor.new(clock_starts_at)
    |> actor.on_message(fn(now, message) {
      case message {
        Read(reply) -> {
          process.send(reply, now)
          actor.continue(now)
        }
        Set(to) -> actor.continue(to)
        Advance(by) -> actor.continue(now + by)
      }
    })
    |> actor.start
    as "the clock starts"
  process.unlink(started.pid)
  ask_support.guard_with(started.pid, fn() { process.kill(started.pid) })
  Clock(subject: started.data)
}

fn read(clock: Clock) -> Int {
  actor.call(
    clock.subject,
    waiting: ask_support.beyond_the_test_ms,
    sending: Read,
  )
}

/// Puts the clock at `now` milliseconds.
pub fn set_clock(rig: Rig, to now: Int) -> Nil {
  process.send(rig.clock.subject, Set(now))
}

// ── The rig ─────────────────────────────────────────────────────────────────

/// A deadline the looker asked its settings for: where to send it, which wait of which tick it
/// ends, and how long after the ask the settings were asked to send it.
pub type Armed {
  Armed(subject: Subject(Deadline), deadline: Deadline, bound_ms: Int)
}

/// The rig of the looker tests: a folder and the file in it, a feed of listings, a clock, the
/// counters, and the looker's settings. `schedule` sends the looker's own subject to the test,
/// which sends the next `Tick` itself, so no test names a period; `deadline` sends the test what
/// the looker asked for, and no deadline comes until the test fires it.
pub type Rig {
  Rig(
    folder: String,
    file: String,
    feed: Feed,
    clock: Clock,
    /// The looker's subject arrives here, once for each tick that ended.
    ticks: Subject(Subject(Tick)),
    /// The looker's request for a deadline arrives here, once for each wait it began.
    armed: Subject(Armed),
    counters: Counters,
    settings: LookSettings(Standin),
  )
}

/// A rig over a folder: the file is `look.rec` in it, the listing is no map, every bound is
/// far beyond a test (`ask_support.beyond_the_test_ms`) and is only handed to the deadline seam,
/// which sends no deadline by itself, and the clock stands at `clock_starts_at` and moves
/// `listing_takes` at each listing.
pub fn rig(folder folder: String) -> Rig {
  let feed = new_feed()
  let clock = new_clock()
  let ticks = process.new_subject()
  let armed = process.new_subject()
  let counters = health.new_counters()
  Rig(
    folder:,
    file: folder <> "/look.rec",
    feed:,
    clock:,
    ticks:,
    armed:,
    counters:,
    settings: LookSettings(
      file: folder <> "/look.rec",
      counters:,
      period_ms: 2000,
      registry_bound_ms: ask_support.beyond_the_test_ms,
      ask_bound_ms: ask_support.beyond_the_test_ms,
      ask_running: fn(reply) { list_from(feed, clock, reply) },
      target_of:,
      deadline: fn(subject, deadline, bound_ms) {
        process.send(armed, Armed(subject:, deadline:, bound_ms:))
      },
      schedule: fn(looker, _delay_ms) { process.send(ticks, looker) },
      clock: fn() { read(clock) },
    ),
  )
}

/// The rig with the two bounds the looker waits by.
pub fn with_bounds(
  rig: Rig,
  registry_ms registry_ms: Int,
  ask_ms ask_ms: Int,
) -> Rig {
  Rig(
    ..rig,
    settings: LookSettings(
      ..rig.settings,
      registry_bound_ms: registry_ms,
      ask_bound_ms: ask_ms,
    ),
  )
}

/// The rig's settings for the real Maps: the same file, counters, bounds, deadline, schedule and clock,
/// the listing asked of `maps` and each running map asked through its own subject.
pub fn world_settings(
  rig: Rig,
  maps maps: Name(registry.Message),
) -> LookSettings(RunningMap) {
  LookSettings(
    file: rig.settings.file,
    counters: rig.settings.counters,
    period_ms: rig.settings.period_ms,
    registry_bound_ms: rig.settings.registry_bound_ms,
    ask_bound_ms: rig.settings.ask_bound_ms,
    ask_running: fn(reply) { registry.ask_running(maps:, reply:) },
    target_of: target_of_running,
    deadline: rig.settings.deadline,
    schedule: rig.settings.schedule,
    clock: rig.settings.clock,
  )
}

/// The listing the looker's seam takes from the feed, in the looker's own process: it moves
/// the clock by `listing_takes`, hands the list to `reply` as the registry does, and gives the
/// feed's pid as the process the looker watches until the reply. A feed holding no list gives
/// the error of a registry that is not running.
fn list_from(
  feed: Feed,
  clock: Clock,
  reply: Subject(List(Standin)),
) -> Result(Pid, Nil) {
  process.send(clock.subject, Advance(listing_takes))
  let held =
    actor.call(
      feed.subject,
      waiting: ask_support.beyond_the_test_ms,
      sending: Current,
    )
  case held {
    Ok(standins) -> {
      process.send(reply, standins)
      Ok(feed.pid)
    }
    Error(Nil) -> Error(Nil)
  }
}

/// Puts the stand-ins the next tick's listing holds, in the order given.
pub fn give_listing(rig: Rig, standins: List(Standin)) -> Nil {
  process.send(rig.feed.subject, Put(Ok(standins)))
}

/// Puts a listing that fails, as the registry's does when Maps is not running.
pub fn list_fails(rig: Rig) -> Nil {
  process.send(rig.feed.subject, Put(Error(Nil)))
}

// ── Starting and ticking ────────────────────────────────────────────────────

/// Starts the looker, which sends itself its first tick, and returns without waiting for it,
/// for a test whose first tick waits on something the test does next. It ends with the test.
pub fn begin(settings: LookSettings(running)) -> Pid {
  let assert Ok(started) = looker.start(settings) as "the looker starts"
  ask_support.guard_with(started.pid, fn() { process.kill(started.pid) })
  started.pid
}

/// Waits until a tick has ended and the looker asks for the next one; returns the looker's
/// subject.
pub fn await_tick(rig: Rig) -> Subject(Tick) {
  open_wait.received(rig.ticks, "the looker's request for its next tick")
}

/// Starts the looker and waits until its first tick has ended. The test sets the listing first.
pub fn start(rig: Rig) -> #(Pid, Subject(Tick)) {
  let pid = begin(rig.settings)
  #(pid, await_tick(rig))
}

/// Sends a tick and waits until it has ended.
pub fn tick(rig: Rig, looker: Subject(Tick)) -> Subject(Tick) {
  send_tick(looker)
  await_tick(rig)
}

/// Sends a tick and returns without waiting for it, for a tick whose wait the test ends.
pub fn send_tick(looker: Subject(Tick)) -> Nil {
  process.send(looker, Tick)
}

// ── Ending a wait ───────────────────────────────────────────────────────────

/// The request for `deadline` that the looker made of its settings, as it made it; a request
/// for another deadline that comes before it is taken and left.
pub fn deadline_asked(rig: Rig, deadline: Deadline) -> Armed {
  let asked =
    open_wait.received(rig.armed, "the looker's request for a deadline")
  case asked.deadline == deadline {
    True -> asked
    False -> deadline_asked(rig, deadline)
  }
}

/// Sends the looker the deadline it asked for, as the settings' timer would when the delay it
/// was asked for had passed.
pub fn fire(armed: Armed) -> Nil {
  process.send(armed.subject, armed.deadline)
}

/// Ends the wait the looker asked `asked` for: waits until the looker holds a monitor on `held`
/// and on nothing else, so every ask but the ones that never end has ended, then fires the
/// deadline and waits until the tick has ended; returns the looker's subject.
pub fn run_out(
  rig: Rig,
  asked asked: Armed,
  looker looker: Pid,
  held held: List(Pid),
) -> Subject(Tick) {
  event_wait.until(
    "the looker holds a monitor on the asks that never end and on nothing else",
    fn() { mailbox_support.monitored(looker) == held },
  )
  fire(asked)
  await_tick(rig)
}

// ── Reading the record ──────────────────────────────────────────────────────

/// The look the file holds, which must be one whole record of this `seq` and `generation`, in a
/// folder that holds nothing but the record: the tick that wrote it has ended, so its sibling
/// is renamed onto it.
pub fn record(rig: Rig, seq seq: Int, generation generation: Int) -> Look {
  let assert Ok(text) = simplifile.read(rig.file) as "the look file is read"
  let assert Ok(written) = look.decode(text)
    as "the file holds one whole record, not a cut, a doubled or an inconsistent one"
  assert written.seq == seq as "the file holds the record of the tick asked for"
  assert written.generation == generation
    as "the record is of this run of the looker"
  let assert Ok(names) = simplifile.read_directory(rig.folder)
    as "the folder is read"
  assert list.sort(names, string.compare) == ["look.rec"]
    as "the folder holds the record and nothing else, so no sibling is left behind"
  written
}

/// The ordinals of the `Look`s the stand-in took that the test has not read yet. The stand-in
/// notes each before it replies, and a record is written after the replies it holds, so the notes
/// of the asks of an ended tick are all there (`already_there`).
pub fn looks_taken(standin: Standin) -> List(Int) {
  already_there.drained(
    from: standin.seen,
    because: "the stand-in notes each Look before it replies, and the test reads after the answer to it, or after the stand-in was settled",
  )
}
