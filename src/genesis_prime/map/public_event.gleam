//// The public events a map runs: who takes part in each and how far its objectives are.
//// A rule of the map: it takes what happened to the map's players and answers what each is
//// told. When an event starts, how it is joined and left and when it ends are the server's
//// choices, marked as guesses where each is fixed: the client's rows give an event's place,
//// radius, objectives, counts and times, and nothing of how the server runs them.

import genesis_prime/data/gap
import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Succeeded,
}
import genesis_prime/data/world/public_event.{
  type Anchor, type Event, type EventType, type Objective, KillTargetGroup,
  OtherEventType, OtherObjective, SubEvent, TimedWin, WorldEvent,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, End, Ended as EventEnded, Joined, Left,
  ObjectiveChanged, ObjectiveNews, Snapshot,
}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/pair
import gleam/result

/// Flags of an objective, read as bezgelor reads them (guesses): it is open when the event
/// starts (0x01), the event does not need it (0x04), its success ends the event (0x10).
const opens_at_start = 0x01

const optional = 0x04

const wins = 0x10

/// A participant leaves beyond this many radii of the anchor (a guess, bezgelor's).
const leave_radii = 1.25

/// How long a run with no participant is kept (a guess, bezgelor's).
const empty_ms = 180_000

/// How long an event that succeeded waits before a new run (a guess, bezgelor's).
const rest_ms = 300_000

/// How a player's unit left the map.
pub type Removal {
  /// Its client goes on: it goes to a camp or a Holocrypt and is told what it left.
  Camped
  /// Its client is gone.
  Ended
}

/// What happens to the map's events.
pub type Input {
  /// A player's client is ready in the map: once for each stay.
  Loaded(player: UnitAddress, place: Place)
  /// A `Loaded` player moved.
  Moved(player: UnitAddress, place: Place)
  /// A player left the map.
  Removed(player: UnitAddress, why: Removal)
  /// A player struck the killing blow on `unit`.
  Killed(by: UnitAddress, unit: target_group.Unit)
  /// The spawns that stay dead in a dungeon's copy changed: the unit of each one.
  Dead(units: List(target_group.Unit))
  /// A dungeon's copy became fresh.
  Reset
  /// A deadline passed (`next_deadline`), with where each `Loaded` player stands when
  /// `standing_wanted` asks for them.
  Due(standing: List(#(UnitAddress, Place)))
}

/// The events of one map that can run.
pub opaque type State {
  State(events: List(Tracked))
}

type Tracked {
  Tracked(
    event: Event,
    anchor: Anchor,
    run: Run,
    /// The end of a rest whose `Due` is still to come: it joins whoever stands there.
    gather_ms: Option(Int),
  )
}

type Run {
  Idle
  Running(Live)
  Resting(until_ms: Int)
}

type Live {
  Live(
    started_ms: Int,
    /// In the order they joined.
    participants: List(UnitAddress),
    objectives: List(Progress),
    /// Since when nobody has taken part.
    empty_since: Option(Int),
  )
}

type Progress {
  Progress(
    objective: Objective,
    status: PublicEventObjectiveStatus,
    count: Int,
    opened_ms: Int,
  )
}

/// The state of a map whose world has these events and stores these creatures. An event that
/// cannot be run to its end never starts.
pub fn new(
  events events: List(Event),
  stored stored: List(target_group.Unit),
) -> State {
  State(
    events: list.filter_map(events, fn(event) {
      case event.anchor {
        Some(anchor) ->
          case can_run(event:, anchor:, stored:) {
            True -> Ok(Tracked(event:, anchor:, run: Idle, gather_ms: None))
            False -> Error(Nil)
          }
        None -> Error(Nil)
      }
    }),
  )
}

/// An open-world event with no condition to its start, whose every objective is a kill of
/// stored creatures or a timed win, at least one of them a kill, none able to fail it and one
/// at least that decides its end. Every objective opens with the run, also one the data does not
/// open at the start (the server's choice, a guess: event 401 opens its countdown alone, and its
/// kills show beside it), so an event whose first objective must be done before the others open
/// is refused.
fn can_run(
  event event: Event,
  anchor anchor: Anchor,
  stored stored: List(target_group.Unit),
) -> Bool {
  let first = list.filter(event.objectives, has(_, opens_at_start))
  open_world(event.event_type)
  && event.parent == 0
  && event.live_event == 0
  && event.min_level == 0
  && event.failure_time_ms == 0
  && anchor.radius >. 0.0
  && list.any(event.objectives, is_kill)
  && list.all(event.objectives, runs(_, stored))
  && {
    list.all(first, has(_, optional))
    || list.length(first) == list.length(event.objectives)
  }
  && list.any(event.objectives, fn(objective) {
    has(objective, wins) || !has(objective, optional)
  })
}

fn open_world(event_type: EventType) -> Bool {
  case event_type {
    WorldEvent | SubEvent -> True
    OtherEventType(..) -> False
  }
}

fn has(objective: Objective, flag: Int) -> Bool {
  int.bitwise_and(objective.flags, flag) != 0
}

fn is_kill(objective: Objective) -> Bool {
  case objective.objective_type {
    KillTargetGroup(..) -> True
    TimedWin | OtherObjective(..) -> False
  }
}

fn runs(objective: Objective, stored: List(target_group.Unit)) -> Bool {
  objective.team == public_event.public_team
  && objective.parent == 0
  && objective.live_event == 0
  && case objective.objective_type {
    KillTargetGroup(targets:) ->
      objective.needed > 0
      && objective.failure_time_ms == 0
      && list.any(stored, target_group.holds(targets, _))
    TimedWin -> True
    OtherObjective(..) -> False
  }
}

/// Whether no event of the map can run, so no input does anything.
pub fn is_empty(state: State) -> Bool {
  state.events == []
}

/// Apply one input at `now_ms`, after every deadline due by then, and answer what each player
/// is told, in the order it is told.
pub fn step(
  state state: State,
  input input: Input,
  now_ms now_ms: Int,
) -> #(State, List(#(UnitAddress, News))) {
  let stepped =
    list.map(state.events, fn(tracked) {
      let #(tracked, due) = settle(tracked, now_ms)
      let #(tracked, told) = apply(tracked, input, now_ms)
      #(tracked, list.append(due, told))
    })
  #(
    State(events: list.map(stepped, pair.first)),
    list.flat_map(stepped, pair.second),
  )
}

/// The earliest time at which the state changes by itself, `None` for no such time.
pub fn next_deadline(state: State) -> Option(Int) {
  state.events
  |> list.flat_map(fn(tracked) {
    option.values([next_change(tracked.run), tracked.gather_ms])
  })
  |> earliest
}

/// Whether a `Due` at `now_ms` needs the places of the map's players: an event's rest has
/// ended and whoever stands in it has not joined yet.
pub fn standing_wanted(state state: State, now_ms now_ms: Int) -> Bool {
  list.any(state.events, gathers(_, now_ms))
}

fn gathers(tracked: Tracked, now_ms: Int) -> Bool {
  case tracked.gather_ms {
    Some(at_ms) -> at_ms <= now_ms
    None -> False
  }
}

fn earliest(times: List(Int)) -> Option(Int) {
  list.reduce(times, int.min) |> option.from_result
}

fn next_change(run: Run) -> Option(Int) {
  case run {
    Idle -> None
    Resting(until_ms:) -> Some(until_ms)
    Running(live) ->
      [dropped_at(live), ..list.map(live.objectives, succeeds_at)]
      |> option.values
      |> earliest
  }
}

fn dropped_at(live: Live) -> Option(Int) {
  option.map(live.empty_since, int.add(_, empty_ms))
}

/// When an active timed win succeeds.
fn succeeds_at(progress: Progress) -> Option(Int) {
  case progress.objective.objective_type {
    TimedWin if progress.status == Active ->
      Some(progress.opened_ms + progress.objective.failure_time_ms)
    TimedWin | KillTargetGroup(..) | OtherObjective(..) -> None
  }
}

/// Every change of the run's own that is due by `now_ms`, in time order.
fn settle(
  tracked: Tracked,
  now_ms: Int,
) -> #(Tracked, List(#(UnitAddress, News))) {
  case next_change(tracked.run) {
    Some(at_ms) if at_ms <= now_ms -> {
      let #(tracked, news) = change(tracked, at_ms)
      let #(tracked, later) = settle(tracked, now_ms)
      #(tracked, list.append(news, later))
    }
    Some(_) | None -> #(tracked, [])
  }
}

/// The change due at `at_ms`: the rest ends, the empty run is dropped, or a timed win
/// succeeds.
fn change(
  tracked: Tracked,
  at_ms: Int,
) -> #(Tracked, List(#(UnitAddress, News))) {
  case tracked.run {
    Idle -> #(tracked, [])
    Resting(..) -> #(Tracked(..tracked, run: Idle), [])
    Running(live) ->
      case dropped_at(live) {
        Some(drop_ms) if drop_ms <= at_ms -> #(Tracked(..tracked, run: Idle), [])
        Some(_) | None ->
          advance(tracked, live, at_ms, fn(progress) {
            case succeeds_at(progress) {
              Some(due_ms) if due_ms <= at_ms ->
                Progress(..progress, status: Succeeded, count: 1)
              Some(_) | None -> progress
            }
          })
      }
  }
}

fn apply(
  tracked: Tracked,
  input: Input,
  now_ms: Int,
) -> #(Tracked, List(#(UnitAddress, News))) {
  case input {
    Loaded(player:, place:) -> arrive(tracked, player, place, now_ms)
    Moved(player:, place:) -> move(tracked, player, place, now_ms)
    Removed(player:, why:) -> remove(tracked, player, why, now_ms)
    Killed(by:, unit:) -> kill(tracked, by, unit, now_ms)
    Due(standing:) -> gather(tracked, standing, now_ms)
    Dead(..) | Reset -> #(tracked, [])
  }
}

/// A client that has just loaded may hold a tracker entry from before, so one near the event
/// that does not join is told to drop it.
fn arrive(
  tracked: Tracked,
  player: UnitAddress,
  place: Place,
  now_ms: Int,
) -> #(Tracked, List(#(UnitAddress, News))) {
  let joined = case within(tracked.anchor, place, radii: 1.0) {
    True -> join(tracked, player, now_ms)
    False -> Error(Nil)
  }
  result.lazy_unwrap(joined, fn() {
    case within(tracked.anchor, place, radii: leave_radii) {
      True -> #(tracked, [#(player, leave(tracked))])
      False -> #(tracked, [])
    }
  })
}

fn move(
  tracked: Tracked,
  player: UnitAddress,
  place: Place,
  now_ms: Int,
) -> #(Tracked, List(#(UnitAddress, News))) {
  case run_with(tracked, player) {
    Ok(live) ->
      case within(tracked.anchor, place, radii: leave_radii) {
        True -> #(tracked, [])
        False -> #(without(tracked, live, player, now_ms), [
          #(player, leave(tracked)),
        ])
      }
    Error(Nil) ->
      case within(tracked.anchor, place, radii: 1.0) {
        True -> join(tracked, player, now_ms) |> result.unwrap(#(tracked, []))
        False -> #(tracked, [])
      }
  }
}

fn remove(
  tracked: Tracked,
  player: UnitAddress,
  why: Removal,
  now_ms: Int,
) -> #(Tracked, List(#(UnitAddress, News))) {
  case run_with(tracked, player) {
    Ok(live) -> {
      let news = case why {
        Camped -> [#(player, leave(tracked))]
        Ended -> []
      }
      #(without(tracked, live, player, now_ms), news)
    }
    Error(Nil) -> #(tracked, [])
  }
}

/// A participant's kill counts for each active kill objective whose group holds the unit.
fn kill(
  tracked: Tracked,
  by: UnitAddress,
  unit: target_group.Unit,
  now_ms: Int,
) -> #(Tracked, List(#(UnitAddress, News))) {
  case run_with(tracked, by) {
    Ok(live) -> advance(tracked, live, now_ms, counted(_, unit))
    Error(Nil) -> #(tracked, [])
  }
}

fn counted(progress: Progress, unit: target_group.Unit) -> Progress {
  case progress.objective.objective_type {
    KillTargetGroup(targets:) ->
      case progress.status == Active && target_group.holds(targets, unit) {
        True -> {
          let needed = progress.objective.needed
          let count = int.min(progress.count + 1, needed)
          let status = case count == needed {
            True -> Succeeded
            False -> Active
          }
          Progress(..progress, status:, count:)
        }
        False -> progress
      }
    TimedWin | OtherObjective(..) -> progress
  }
}

/// The end of a rest: each player standing in the event moves into it.
fn gather(
  tracked: Tracked,
  standing: List(#(UnitAddress, Place)),
  now_ms: Int,
) -> #(Tracked, List(#(UnitAddress, News))) {
  use <- bool.guard(when: !gathers(tracked, now_ms), return: #(tracked, []))
  list.fold(
    standing,
    #(Tracked(..tracked, gather_ms: None), []),
    fn(taken, stands) {
      let #(tracked, news) = taken
      let #(tracked, told) = move(tracked, stands.0, stands.1, now_ms)
      #(tracked, list.append(news, told))
    },
  )
}

/// Whether the place is within that many radii of the anchor on the ground: height does not
/// count.
fn within(anchor: Anchor, place: Place, radii radii: Float) -> Bool {
  let east = start_place.x(place) -. anchor.x
  let north = start_place.z(place) -. anchor.z
  let limit = anchor.radius *. radii
  east *. east +. north *. north <=. limit *. limit
}

/// The run the player takes part in.
fn run_with(tracked: Tracked, player: UnitAddress) -> Result(Live, Nil) {
  case tracked.run {
    Running(live) ->
      case list.contains(live.participants, player) {
        True -> Ok(live)
        False -> Error(Nil)
      }
    Idle | Resting(..) -> Error(Nil)
  }
}

fn leave(tracked: Tracked) -> News {
  Left(event_id: tracked.event.id, reason: LeftArea)
}

/// The player joins the run, or starts one: `Error` while the event rests. It is told to
/// drop the event and then how the run stands.
fn join(
  tracked: Tracked,
  player: UnitAddress,
  now_ms: Int,
) -> Result(#(Tracked, List(#(UnitAddress, News))), Nil) {
  let live = case tracked.run {
    Idle ->
      Ok(Live(
        started_ms: now_ms,
        participants: [player],
        objectives: list.map(tracked.event.objectives, fn(objective) {
          Progress(objective:, status: Active, count: 0, opened_ms: now_ms)
        }),
        empty_since: None,
      ))
    Running(live) ->
      Ok(
        Live(
          ..live,
          participants: list.append(live.participants, [player]),
          empty_since: None,
        ),
      )
    Resting(..) -> Error(Nil)
  }
  use live <- result.map(live)
  let snapshot =
    Snapshot(
      event_id: tracked.event.id,
      elapsed_ms: now_ms - live.started_ms,
      objectives: list.map(live.objectives, objective_news(_, now_ms)),
      places: [tracked.anchor.world_location],
    )
  #(Tracked(..tracked, run: Running(live)), [
    #(player, leave(tracked)),
    #(player, Joined(snapshot:)),
  ])
}

/// The run goes on without the player.
fn without(
  tracked: Tracked,
  live: Live,
  player: UnitAddress,
  now_ms: Int,
) -> Tracked {
  let participants =
    list.filter(live.participants, fn(other) { other != player })
  let empty_since = case participants {
    [] -> Some(now_ms)
    [_, ..] -> None
  }
  Tracked(..tracked, run: Running(Live(..live, participants:, empty_since:)))
}

/// Take each objective's progress as `changed` answers it, tell each participant of each
/// one that differs, and end the event when that succeeds it.
fn advance(
  tracked: Tracked,
  live: Live,
  at_ms: Int,
  changed: fn(Progress) -> Progress,
) -> #(Tracked, List(#(UnitAddress, News))) {
  let objectives = list.map(live.objectives, changed)
  let changes =
    list.filter(objectives, fn(progress) {
      !list.contains(live.objectives, progress)
    })
  let live = Live(..live, objectives:)
  let told =
    list.map(changes, fn(progress) {
      ObjectiveChanged(objective: objective_news(progress, at_ms))
    })
  case changes != [] && won(objectives) {
    False -> #(
      Tracked(..tracked, run: Running(live)),
      to_each(live.participants, told),
    )
    True -> {
      let ended =
        EventEnded(end: End(
          event_id: tracked.event.id,
          elapsed_ms: at_ms - live.started_ms,
          objectives: list.map(objectives, fn(progress) {
            #(progress.objective.id, progress.status)
          }),
        ))
      let until_ms = at_ms + rest_ms
      #(
        Tracked(..tracked, run: Resting(until_ms:), gather_ms: Some(until_ms)),
        to_each(live.participants, list.append(told, [ended])),
      )
    }
  }
}

/// An objective whose success ends the event has succeeded; with no such objective, every
/// one the event needs has.
fn won(objectives: List(Progress)) -> Bool {
  let succeeded = fn(progress: Progress) { progress.status == Succeeded }
  case list.filter(objectives, fn(progress) { has(progress.objective, wins) }) {
    [] ->
      list.all(objectives, fn(progress) {
        has(progress.objective, optional) || succeeded(progress)
      })
    winning -> list.any(winning, succeeded)
  }
}

fn to_each(
  players: List(UnitAddress),
  news: List(News),
) -> List(#(UnitAddress, News)) {
  list.flat_map(players, fn(player) { list.map(news, pair.new(player, _)) })
}

fn objective_news(progress: Progress, now_ms: Int) -> ObjectiveNews {
  ObjectiveNews(
    id: progress.objective.id,
    status: progress.status,
    count: progress.count,
    needed: progress.objective.needed,
    elapsed_ms: now_ms - progress.opened_ms,
    place: progress.objective.world_location,
  )
}

/// The `publicEventObjectiveTypeEnum` values the rule runs.
pub fn handled_types() -> List(Int) {
  [0, 13]
}

/// What the rule does not do.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "an open-world event starts only when each of its objectives is a kill of a group or a timed win on the Public Team, with its targets stored as spawns, so every other event never starts",
      "an event of a dungeon, raid, shiphand, expedition or any other non-open-world type never starts",
      "a sub-event of a parent event, a live event's event, an event with a minimum level and an objective with a parent are not run",
      "a failure timer other than a timed win's is not run, so an event with one never starts",
      "an objective that opens after the run starts is not run",
      "a kill objective that names no group, for which the client marks every unit, is not run, so an event with one never starts",
      "what a timed win's end starts, such as a new wave, is not run",
      "a kill counts only for the player who struck the killing blow, and only when that player is in the event",
      "there are no votes, teams other than the Public Team, stats, medals, scoreboard, rewards or end lists",
      "a run's progress is lost when its map stops or crashes",
    ],
    fn(missing) { gap.Entry(area: "Public events", missing:) },
  )
}
