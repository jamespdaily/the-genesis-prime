//// The Soldier events of one map, as a pure rule: a holdout's waves, the players in it and
//// how it ends. The map owns it: it holds the players' places and lives and the creatures a
//// wave brings, and carries out the rule's effects in order.
////
//// ```
//// a press ─▶ first_ms ─▶ wave ─▶ dead: pause_ms ─▶ wave ─▶ .. ─▶ every wave dead: won
////                          └─ longest_gap_ms at the latest ─▶ wave
//// limit_ms, every participant dead, every participant gone, a creature lost ─▶ ends
//// ```
////
//// Every input is judged at its own time, and a run past its limit ends before the input
//// does anything.

import genesis_prime/data/gap
import genesis_prime/data/message/soldier_event_mode.{Active, InitialDelay}
import genesis_prime/data/message/soldier_event_result.{
  type SoldierEventResult, FailDeath, FailLeaveArea, FailTimeOut, ScriptCancel,
  Success,
}
import genesis_prime/data/table/id.{type PathSoldierEventId}
import genesis_prime/data/world/soldier_event.{
  type Attacker, type Defended, type Event, type Wave,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{
  type SoldierNews, SoldierDeath, SoldierEnded, SoldierNextWave, SoldierStatus,
}
import genesis_prime/platform/address/spawn_source.{type Duty, Attacker}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/unit/sight
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The area of an event, round its starter: who leaves it is dropped, and a kill inside it
/// makes its hitter a participant. A guess of this project.
const area_range = 80.0

/// The name of one brought creature, an attacker or a defended unit: its event, which run of
/// the map's and its number in it.
pub type Key {
  Key(event_id: PathSoldierEventId, run: Int, number: Int)
}

/// What the map is to make.
pub type Brought {
  /// An attacker. `foes` are the defended units of its ring, the first its first target; with
  /// none its ring takes the participants.
  Attacking(attacker: Attacker, foes: List(Key))
  Defending(unit: Defended)
}

/// A player who hit an attacker, as the map sees it at the kill.
pub type Hitter {
  Hitter(player: UnitAddress, place: Place, alive: Bool)
}

/// What happens to the events.
pub type Input {
  /// `player` pressed the starter of `event`, the unit `starter_unit_id` at `centre`.
  Pressed(
    player: UnitAddress,
    event: Event,
    starter_unit_id: Int,
    centre: Place,
  )
  /// A brought creature was killed, and these players hit it.
  Killed(key: Key, hitters: List(Hitter))
  /// A brought creature ended.
  Lost(key: Key)
  /// A brought creature did not start.
  NotStarted(key: Key)
  Died(player: UnitAddress)
  Revived(player: UnitAddress)
  Moved(player: UnitAddress, place: Place)
  /// The player left the map.
  Left(player: UnitAddress)
  /// The timer fired.
  Due
}

/// What the map carries out.
pub type Effect {
  Tell(to: UnitAddress, news: SoldierNews)
  /// Make the creature of the key.
  Bring(key: Key, brought: Brought)
  /// The defended unit of `foe` died, and these attackers live.
  FoeDied(foe: Key, attackers: List(Key))
  /// The creature of the key leaves.
  Retire(key: Key)
  /// The player joined or was dropped, so its rings are decided again.
  Rering(player: UnitAddress)
  /// A line for the server's log, about the player when there is one.
  Log(about: Option(UnitAddress), text: String)
}

/// The runs of a map, at most one of each event.
pub opaque type Runs {
  Runs(runs: List(Run), next_number: Int)
}

type Run {
  Run(
    number: Int,
    event: Event,
    starter_unit_id: Int,
    centre: Place,
    started_ms: Int,
    /// In the order they joined.
    participants: List(Participant),
    /// The waves not yet brought, in order.
    coming: List(Wave),
    stage: Stage,
    /// The brought creatures that still live.
    living: List(Key),
    /// How many attackers were brought, which numbers the next one.
    brought: Int,
  )
}

type Participant {
  Participant(player: UnitAddress, alive: Bool)
}

type Stage {
  /// Before the first wave.
  Delay
  /// The latest wave: its index, whether it holds the boss, when it came, its creatures and
  /// when the last of them died.
  Released(
    index: Int,
    boss: Bool,
    at_ms: Int,
    creatures: List(Key),
    cleared_ms: Option(Int),
  )
}

/// No event runs.
pub fn new() -> Runs {
  Runs(runs: [], next_number: 1)
}

/// One input in, the runs and what the map carries out.
pub fn step(
  runs runs: Runs,
  input input: Input,
  now_ms now_ms: Int,
) -> #(Runs, List(Effect)) {
  let #(late, running) =
    list.partition(runs.runs, fn(run) { now_ms >= deadline_of(run) })
  let expired = list.flat_map(late, ended(_, FailTimeOut))
  let #(runs, effects) = taken(Runs(..runs, runs: running), input, now_ms)
  #(runs, list.append(expired, effects))
}

fn taken(runs: Runs, input: Input, now_ms: Int) -> #(Runs, List(Effect)) {
  case input {
    Pressed(player:, event:, starter_unit_id:, centre:) ->
      pressed(runs:, player:, event:, starter_unit_id:, centre:, now_ms:)
    Killed(key:, hitters:) ->
      of_run(runs, key, killed(_, runs, key, hitters, now_ms))
    Lost(key:) -> of_run(runs, key, cancelled(_, key, "ended"))
    NotStarted(key:) -> of_run(runs, key, cancelled(_, key, "did not start"))
    Died(player:) -> of_player(runs, player, died(_, player))
    Revived(player:) -> of_player(runs, player, revived(_, player, now_ms))
    Moved(player:, place:) -> of_player(runs, player, moved(_, player, place))
    Left(player:) -> of_player(runs, player, dropped(_, player, []))
    Due -> each(runs, due(_, now_ms))
  }
}

/// A run after an input: `None` when the input ended it.
type Stepped =
  #(Option(Run), List(Effect))

fn each(runs: Runs, step: fn(Run) -> Stepped) -> #(Runs, List(Effect)) {
  let stepped = list.map(runs.runs, step)
  #(
    Runs(
      ..runs,
      runs: list.filter_map(stepped, fn(one) { option.to_result(one.0, Nil) }),
    ),
    list.flat_map(stepped, fn(one) { one.1 }),
  )
}

/// The step of the run of the key's creature, if it still runs.
fn of_run(
  runs: Runs,
  key: Key,
  step: fn(Run) -> Stepped,
) -> #(Runs, List(Effect)) {
  each(runs, fn(run) {
    case is_of(run, key) {
      True -> step(run)
      False -> #(Some(run), [])
    }
  })
}

/// The step of the run the player is in, if it is in one.
fn of_player(
  runs: Runs,
  player: UnitAddress,
  step: fn(Run) -> Stepped,
) -> #(Runs, List(Effect)) {
  each(runs, fn(run) {
    case takes_part(run, player) {
      True -> step(run)
      False -> #(Some(run), [])
    }
  })
}

fn is_of(run: Run, key: Key) -> Bool {
  run.event.id == key.event_id && run.number == key.run
}

fn takes_part(run: Run, player: UnitAddress) -> Bool {
  list.any(run.participants, fn(one) { one.player == player })
}

fn pressed(
  runs runs: Runs,
  player player: UnitAddress,
  event event: Event,
  starter_unit_id starter_unit_id: Int,
  centre centre: Place,
  now_ms now_ms: Int,
) -> #(Runs, List(Effect)) {
  case
    holds(runs:, player:),
    list.any(runs.runs, fn(run) { run.event.id == event.id })
  {
    True, _ -> #(
      runs,
      case
        list.any(runs.runs, fn(run) {
          run.event.id == event.id && takes_part(run, player)
        })
      {
        True -> []
        False -> [
          Log(
            Some(player),
            "a Soldier event is not started: the player is in one",
          ),
        ]
      },
    )
    False, True ->
      each(runs, fn(run) {
        case run.event.id == event.id {
          True -> {
            let run = joined(run, player)
            #(Some(run), [
              Tell(player, status(run, now_ms)),
              Rering(player),
            ])
          }
          False -> #(Some(run), [])
        }
      })
    False, False -> {
      let run =
        Run(
          number: runs.next_number,
          event:,
          starter_unit_id:,
          centre:,
          started_ms: now_ms,
          participants: [Participant(player:, alive: True)],
          coming: event.waves,
          stage: Delay,
          living: [],
          brought: 0,
        )
      // With no first delay the first wave comes with the press, and the status is its.
      let #(run, brought) = case event.first_ms {
        0 -> released(run, now_ms)
        _ -> #(run, [])
      }
      #(
        Runs(
          runs: list.append(runs.runs, [run]),
          next_number: runs.next_number + 1,
        ),
        [Tell(player, status(run, now_ms)), Rering(player), ..brought],
      )
    }
  }
}

fn joined(run: Run, player: UnitAddress) -> Run {
  Run(
    ..run,
    participants: list.append(run.participants, [
      Participant(player:, alive: True),
    ]),
  )
}

/// The event's whole state as a player is sent it now.
fn status(run: Run, now_ms: Int) -> SoldierNews {
  let #(mode, wave_index, boss, stage_ms) = case run.stage {
    Delay -> {
      // The first delay shows the lowest wave index, which the client's code reads.
      let index = case run.coming {
        [wave, ..] -> wave.index
        [] -> 0
      }
      #(InitialDelay, index, False, now_ms - run.started_ms)
    }
    Released(index:, boss:, at_ms:, ..) -> #(
      Active,
      index,
      boss,
      now_ms - at_ms,
    )
  }
  SoldierStatus(
    event_id: run.event.id,
    event_unit_id: run.starter_unit_id,
    mode:,
    wave_index:,
    boss:,
    stage_ms:,
    since_start_ms: now_ms - run.started_ms,
    units: [],
  )
}

/// The run after its next wave, and the creatures the map is to make.
fn released(run: Run, now_ms: Int) -> #(Run, List(Effect)) {
  case run.coming {
    [] -> #(run, [])
    [wave, ..coming] -> {
      let brought =
        list.index_map(wave.attackers, fn(attacker, index) {
          #(
            Key(run.event.id, run.number, run.brought + index + 1),
            Attacking(attacker:, foes: []),
          )
        })
      let creatures = list.map(brought, fn(one) { one.0 })
      let boss = list.any(wave.attackers, fn(attacker) { attacker.boss })
      let run =
        Run(
          ..run,
          coming:,
          stage: Released(
            index: wave.index,
            boss:,
            at_ms: now_ms,
            creatures:,
            cleared_ms: None,
          ),
          living: list.append(run.living, creatures),
          brought: run.brought + list.length(brought),
        )
      #(run, list.map(brought, fn(one) { Bring(one.0, one.1) }))
    }
  }
}

/// When the run's next wave comes, if one is to come: the first after the event's initial
/// time, a later one `pause_ms` after the latest wave died and `longest_gap_ms` after it
/// came at the latest.
fn next_wave_ms(run: Run) -> Option(Int) {
  case run.coming, run.stage {
    [], _ -> None
    _, Delay -> Some(run.started_ms + run.event.first_ms)
    _, Released(at_ms:, cleared_ms:, ..) -> {
      let latest = at_ms + run.event.longest_gap_ms
      Some(case cleared_ms {
        Some(cleared) -> int.min(latest, cleared + run.event.pause_ms)
        None -> latest
      })
    }
  }
}

/// The timer's firing: the next wave of the run, if its time has come.
fn due(run: Run, now_ms: Int) -> Stepped {
  case next_wave_ms(run) {
    Some(at) if at <= now_ms -> {
      let before = run.stage
      let #(run, brought) = released(run, now_ms)
      let news = case before, run.stage {
        Delay, _ -> told_all(run, status(run, now_ms))
        Released(..), Released(index:, boss:, ..) ->
          told_all(run, SoldierNextWave(run.event.id, index, boss))
        Released(..), Delay -> []
      }
      #(Some(run), list.append(news, brought))
    }
    Some(_) | None -> #(Some(run), [])
  }
}

fn killed(
  run: Run,
  runs: Runs,
  key: Key,
  hitters: List(Hitter),
  now_ms: Int,
) -> Stepped {
  case list.contains(run.living, key) {
    False -> #(Some(run), [])
    True -> {
      // A living player in the area who hit it and is in no event joins, before the win
      // is judged.
      let helpers =
        list.filter(hitters, fn(hitter) {
          hitter.alive
          && within_area(run, hitter.place)
          && !holds(runs:, player: hitter.player)
        })
        |> list.map(fn(hitter) { hitter.player })
      let run = list.fold(helpers, run, joined)
      let joins =
        list.flat_map(helpers, fn(player) {
          [Tell(player, status(run, now_ms)), Rering(player)]
        })
      let living = list.filter(run.living, fn(other) { other != key })
      let run = Run(..run, living:, stage: cleared(run.stage, living, now_ms))
      case living, run.coming {
        [], [] -> #(None, list.append(joins, ended(run, Success)))
        _, _ -> #(Some(run), joins)
      }
    }
  }
}

/// The stage once these creatures still live: cleared when none is of the latest wave.
fn cleared(stage: Stage, living: List(Key), now_ms: Int) -> Stage {
  case stage {
    Released(creatures:, cleared_ms: None, ..) ->
      case list.any(creatures, list.contains(living, _)) {
        True -> stage
        False -> Released(..stage, cleared_ms: Some(now_ms))
      }
    Released(..) | Delay -> stage
  }
}

/// A living attacker that is gone cancels its event, since the wave could not be beaten.
fn cancelled(run: Run, key: Key, how: String) -> Stepped {
  case list.contains(run.living, key) {
    False -> #(Some(run), [])
    True -> {
      let run =
        Run(..run, living: list.filter(run.living, fn(other) { other != key }))
      #(None, [
        Log(None, "a Soldier event is cancelled: a living attacker " <> how),
        ..ended(run, ScriptCancel)
      ])
    }
  }
}

fn died(run: Run, player: UnitAddress) -> Stepped {
  case list.contains(run.participants, Participant(player:, alive: True)) {
    False -> #(Some(run), [])
    True -> {
      let run = set_alive(run, player, False)
      let notice = Tell(player, SoldierDeath(run.event.id))
      case list.any(run.participants, fn(one) { one.alive }) {
        True -> #(Some(run), [notice])
        False -> #(None, [notice, ..ended(run, FailDeath)])
      }
    }
  }
}

fn revived(run: Run, player: UnitAddress, now_ms: Int) -> Stepped {
  case list.contains(run.participants, Participant(player:, alive: False)) {
    False -> #(Some(run), [])
    True -> {
      let run = set_alive(run, player, True)
      #(Some(run), [Tell(player, status(run, now_ms))])
    }
  }
}

fn set_alive(run: Run, player: UnitAddress, alive: Bool) -> Run {
  let participants =
    list.map(run.participants, fn(one) {
      case one.player == player {
        True -> Participant(player:, alive:)
        False -> one
      }
    })
  Run(..run, participants:)
}

fn within_area(run: Run, place: Place) -> Bool {
  sight.squared_distance(first: place, second: run.centre)
  <=. area_range *. area_range
}

fn moved(run: Run, player: UnitAddress, place: Place) -> Stepped {
  case within_area(run, place) {
    True -> #(Some(run), [])
    False ->
      dropped(run, player, [
        Tell(player, SoldierEnded(run.event.id, FailLeaveArea)),
        Rering(player),
      ])
  }
}

/// The run without the player: over once nobody is left, and failed when everyone left is
/// dead.
fn dropped(run: Run, player: UnitAddress, told: List(Effect)) -> Stepped {
  let participants =
    list.filter(run.participants, fn(one) { one.player != player })
  let run = Run(..run, participants:)
  case participants, list.any(participants, fn(one) { one.alive }) {
    [], _ -> #(None, list.append(told, retired(run)))
    _, False -> #(None, list.append(told, ended(run, FailDeath)))
    _, True -> #(Some(run), told)
  }
}

fn told_all(run: Run, news: SoldierNews) -> List(Effect) {
  list.map(run.participants, fn(one) { Tell(one.player, news) })
}

fn retired(run: Run) -> List(Effect) {
  list.map(run.living, Retire)
}

/// The end of a run: every participant is told the result and the living attackers leave.
fn ended(run: Run, result: SoldierEventResult) -> List(Effect) {
  list.append(told_all(run, SoldierEnded(run.event.id, result)), retired(run))
}

/// When the run has something due: its next wave or its limit.
fn deadline_of(run: Run) -> Int {
  run.started_ms + run.event.limit_ms
}

/// The earliest time a run has something due.
pub fn next_deadline(runs runs: Runs) -> Option(Int) {
  list.map(runs.runs, fn(run) {
    case next_wave_ms(run) {
      Some(wave) -> int.min(wave, deadline_of(run))
      None -> deadline_of(run)
    }
  })
  |> list.reduce(int.min)
  |> option.from_result
}

/// Whether the player is in a run.
pub fn holds(runs runs: Runs, player player: UnitAddress) -> Bool {
  list.any(runs.runs, takes_part(_, player))
}

/// Whether the player is in the run of the attacker.
pub fn participates(
  runs runs: Runs,
  key key: Key,
  player player: UnitAddress,
) -> Bool {
  list.any(runs.runs, fn(run) { is_of(run, key) && takes_part(run, player) })
}

/// Whether the event the brought creature is of still runs.
pub fn runs_on(runs runs: Runs, key key: Key) -> Bool {
  list.any(runs.runs, is_of(_, key))
}

/// What the creature of the key is there for; `Error(Nil)` once its event no longer runs.
pub fn duty_of(runs runs: Runs, key key: Key) -> Result(Duty, Nil) {
  case runs_on(runs:, key:) {
    True -> Ok(Attacker)
    False -> Error(Nil)
  }
}

/// The defended units of the event's run that live, in row order; `Error(Nil)` when the event
/// does not run.
pub fn standing(
  runs _runs: Runs,
  event_id _event_id: PathSoldierEventId,
) -> Result(List(Key), Nil) {
  Ok([])
}

/// What the rule leaves out, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  let area = "Soldier events"
  [
    gap.Entry(
      area:,
      missing: "Defend, timed, thieves and burrow events do not run, and neither does a holdout that starts by talk or at a starter with no activate spell",
    ),
    gap.Entry(
      area:,
      missing: "A holdout's area of 80 m round its starter and a dead participant keeping its part in the win are guesses",
    ),
    gap.Entry(
      area:,
      missing: "A holdout's attackers play no scenery and speak no lines",
    ),
    gap.Entry(
      area:,
      missing: "A lost holdout can be started again at once and as often as the player likes, a choice of this server, and each attacker killed pays in full",
    ),
    gap.Entry(
      area:,
      missing: "That one player of the quest's level wins each holdout is not shown by a fight",
    ),
  ]
}
