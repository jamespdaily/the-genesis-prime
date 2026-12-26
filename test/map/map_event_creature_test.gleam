//// How a map carries out what its event rule asks of creatures: the run-only spawns it
//// brings and takes away, the stored ones it uses, and the mark each player is sent for an
//// event's unit. The map is World 3460 on the fixture's rows, with PublicEvent 262 (a
//// hidden cave, which fails after 600,000 ms) or 238 moved to that world. What the events
//// themselves do with each input is `map/public_event_record_test`.

import genesis_prime/data/table/id.{PublicEventId, PublicEventObjectiveId}
import genesis_prime/data/world/public_event.{
  type Record, type Start, Area, Circle, Stored, UnitRecord,
}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{
  type QuietServiceStep, LogError, OwnEvent, ServiceTimerFired, Started, TimerId,
  Told,
}
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/public_event/news.{Ended, Joined, Left, Marked}
import gleam/list
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/event_record_support as records
import support/fixture_tables
import support/map_spawn_support as spawns
import support/planted_table
import support/public_event_support as news_of
import tools/owned_test

/// The unit id of the Virtual Battle Beast, which a map may start.
const beast = 73_464

/// Runs the body on a started map of World 3460 that runs the event of this record and
/// stores these spawns.
fn on_event(
  record record: Record,
  stored stored: List(Spawn),
  body body: fn(State) -> a,
) -> a {
  use tables <- fixture_tables.changes(edits: [
    #("PublicEvent", record.event_id.value, [
      #("worldId", planted_table.Integer(3460)),
    ]),
  ])
  let state =
    map_support.on_tables(
      tables:,
      spawns: stored,
      kinds: spawns.default_kinds(),
      events: [record],
    )
  let #(state, _) =
    spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started))
  body(state)
}

/// Event 262 starting by `start`, with two beasts brought 5 and 10 metres east.
fn cave(start: Start) -> Record {
  records.record(
    event_id: 262,
    start:,
    goals: [records.goal(1020, step: 1)],
    units: records.brought(1020, creature: beast, from: 1, count: 2)
      |> list.map(fn(unit) {
        UnitRecord(..unit, x: case unit.number {
          1 -> 5.0
          _ -> 10.0
        })
      }),
  )
}

/// Event 238 using the stored beast that stands 5 metres east, in an area no walk of the
/// test leaves.
fn ascendant() -> Record {
  records.record(
    event_id: 238,
    start: Area(Circle(x: 0.0, z: 0.0, radius: 100_000.0)),
    goals: [records.goal(946, step: 1)],
    units: records.brought(946, creature: beast, from: 1, count: 1)
      |> list.map(fn(unit) { UnitRecord(..unit, origin: Stored, x: 5.0) }),
  )
}

fn near() -> Start {
  Area(Circle(x: 0.0, z: 0.0, radius: 100.0))
}

/// The creature of the spawn answers the sight connection `connection` holds with its
/// picture.
fn pictured(
  state: State,
  at_ms: Int,
  spawn: Int,
  connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, life) = spawns.creature_of(state:, spawn:)
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(
          map_message.Snapshot(
            unit_id:,
            life:,
            by: map_support.unit(state:, connection:),
            generation: spawns.generation_of(state:, spawn:, connection:),
            burst: [],
          ),
        ),
      ),
    ),
  )
}

/// The marks the step sends connection `connection`, each as the unit's id.
fn marks(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
) -> List(Int) {
  list.filter_map(news_of.noticed_to(taken, state, connection), fn(news) {
    case news {
      Marked(unit_id:, ..) -> Ok(unit_id)
      _ -> Error(Nil)
    }
  })
}

fn unit_of(state: State, spawn: Int) -> Int {
  spawns.creature_of(state:, spawn:).0
}

pub fn the_map_marks_a_unit_after_it_is_created_test() -> Nil {
  use <- owned_test.run(60_000)
  let bystander = spawn_support.battle_beast(number: 1, x: 20.0)
  use state <- on_event(record: cave(near()), stored: [bystander])
  // Coming into sight: the units are not marked before their picture, and are with it.
  let #(state, started) =
    spawns.arrive(state:, at_ms: 6000, connection: 1, x: 0.0)
  assert marks(started, state, 1) == []
    as "no unit is created for the client yet"
  let #(state, first) = pictured(state, 6100, -1, 1)
  assert news_of.noticed_to(first, state, 1)
    == [
      Marked(
        unit_id: unit_of(state, -1),
        event_id: PublicEventId(262),
        objectives: [PublicEventObjectiveId(1020)],
      ),
    ]
  let #(state, second) = pictured(state, 6100, -2, 1)
  assert marks(second, state, 1) == [unit_of(state, -2)]
  // A unit of no event is pictured with no mark.
  let #(state, other) = pictured(state, 6100, 1, 1)
  assert marks(other, state, 1) == []
  // A player that joins with one unit pictured and one on its way: the first is marked
  // after the join, the second with its picture.
  let #(state, _) = spawns.join(state:, at_ms: 7000, connection: 2, x: 0.0)
  let #(state, _) = pictured(state, 7000, -1, 2)
  let #(state, joined) = spawns.ready(state:, at_ms: 7100, connection: 2)
  let told = news_of.noticed_to(joined, state, 2)
  let assert [Left(..), Joined(..), Marked(unit_id: marked, ..)] = told
    as "the mark follows the join"
  assert marked == unit_of(state, -1)
  let #(state, late) = pictured(state, 7200, -2, 2)
  assert marks(late, state, 2) == [unit_of(state, -2)]
}

/// The end of each creature these starts made, at `at_ms`.
fn ended(
  state: State,
  at_ms: Int,
  starts: List(#(step.WatchId, step.CreatureStart)),
) -> State {
  list.fold(starts, state, fn(state, start) {
    spawns.creature_ended(state:, at_ms:, watch: start.0).0
  })
}

fn retired(taken: QuietServiceStep(map_message.Outgoing)) -> List(Int) {
  list.filter_map(spawns.creature_sends(taken), fn(sent) {
    case sent.1 {
      "Retire" -> Ok(sent.0)
      _ -> Error(Nil)
    }
  })
}

pub fn the_map_starts_and_removes_an_events_creatures_test() -> Nil {
  use <- owned_test.run(60_000)
  // In a player's sight: both start for the player, and go once they are killed and the
  // event is won.
  {
    use state <- on_event(record: cave(near()), stored: [])
    let #(state, taken) =
      spawns.arrive(state:, at_ms: 6000, connection: 1, x: 0.0)
    let starts = spawns.starts(taken)
    assert list.map(starts, fn(start) { start.1.unit_id })
      == [unit_of(state, -1), unit_of(state, -2)]
    assert list.all(starts, fn(start) {
      spawns.first_viewers(start.1) == [map_support.unit(state:, connection: 1)]
    })
    let units = [unit_of(state, -1), unit_of(state, -2)]
    let #(state, one) = spawns.slay(state:, at_ms: 7000, spawn: -1)
    assert retired(one) == []
    let #(state, last) = spawns.slay(state:, at_ms: 7100, spawn: -2)
    let assert Ok(Ended(end:)) = list.last(news_of.noticed_to(last, state, 1))
      as "the last kill ends the event"
    assert end.won
    assert retired(last) == units
    let state = ended(state, 8000, starts)
    assert spawns.dormant(state, -1) && spawns.dormant(state, -2)
  }
  // With no player seeing the place: they start for nobody, and go when the event fails.
  let wide = Area(Circle(x: 0.0, z: 0.0, radius: 100_000.0))
  use state <- on_event(record: cave(wide), stored: [])
  let #(state, taken) =
    spawns.arrive(state:, at_ms: 6000, connection: 1, x: 5000.0)
  let starts = spawns.starts(taken)
  assert list.length(starts) == 2
  assert list.all(starts, fn(start) { start.1.viewers == [] })
  let units = [unit_of(state, -1), unit_of(state, -2)]
  let assert [#(timer, _)] =
    list.filter(spawns.timers(taken), fn(timer) { timer.1 == 600_000 })
    as "the event's failure time arms one timer"
  let #(state, failed) =
    spawns.feed(
      state:,
      at_ms: 606_000,
      event: OwnEvent(ServiceTimerFired(timer: TimerId(timer))),
    )
  assert retired(failed) == units
  let state = ended(state, 607_000, starts)
  assert spawns.dormant(state, -1) && spawns.dormant(state, -2)
}

pub fn a_removed_event_creature_stays_gone_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_event(record: cave(near()), stored: [])
  let #(state, taken) =
    spawns.arrive(state:, at_ms: 6000, connection: 1, x: 0.0)
  let starts = spawns.starts(taken)
  let #(state, _) = spawns.slay(state:, at_ms: 7000, spawn: -1)
  let #(state, _) = spawns.slay(state:, at_ms: 7100, spawn: -2)
  // The corpses end after the event did, with the player still at the place.
  let #(watch, state) = case starts {
    [one, two] -> #(two.0, ended(state, 8000, [one]))
    _ -> panic as "two creatures were started"
  }
  let #(state, last) = spawns.creature_ended(state:, at_ms: 8100, watch:)
  assert spawns.starts(last) == []
  assert support.logs_of(step: last, level: LogError) == []
  assert spawns.dormant(state, -1) && spawns.dormant(state, -2)
  // Nothing starts them again: not the player walking away and back, nor the sweep.
  let #(state, away) = spawns.sweep(state:, at_ms: 80_000)
  let #(_, back) = spawns.sweep(state:, at_ms: 160_000)
  assert spawns.starts(away) == []
  assert spawns.starts(back) == []
}

pub fn a_borrowed_creature_is_not_retired_during_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = spawn_support.battle_beast(number: 1, x: 5.0)
  use state <- on_event(record: ascendant(), stored: [stored])
  let #(state, taken) =
    spawns.arrive(state:, at_ms: 6000, connection: 1, x: 0.0)
  assert spawns.starts(taken) == []
    as "the event uses the stored creature and starts none of its own"
  let #(state, pictured_now) = pictured(state, 6100, 1, 1)
  assert marks(pictured_now, state, 1) == [unit_of(state, 1)]
  // The player walks out of its sight, and the sweep passes long after its idle time.
  let #(state, _) =
    spawns.move_to(state:, at_ms: 7000, connection: 1, place: spawns.at(3000.0))
  let #(state, first) = spawns.sweep(state:, at_ms: 80_000)
  let #(state, second) = spawns.sweep(state:, at_ms: 160_000)
  assert retired(first) == []
  assert retired(second) == []
  // Back in sight, it is the same creature, marked again with its picture.
  let #(state, _) =
    spawns.move_to(state:, at_ms: 161_000, connection: 1, place: spawns.at(0.0))
  let #(state, again) = pictured(state, 161_100, 1, 1)
  assert marks(again, state, 1) == [unit_of(state, 1)]
  // A participant's kill of it wins the event, and it stays the world's.
  let #(state, won) =
    news_of.relay_kill(
      state:,
      at_ms: 162_000,
      spawn: 1,
      connection: 1,
      creature_id: beast,
      faction_id: 219,
    )
  assert list.any(news_of.noticed_to(won, state, 1), fn(news) {
    case news {
      Ended(end:) -> end.won
      _ -> False
    }
  })
    as "its kill ends the event"
  assert retired(won) == []
  let #(state, _) = spawns.slay(state:, at_ms: 162_100, spawn: 1)
  assert !spawns.dormant(state, 1)
}

pub fn a_creature_that_fails_to_start_is_no_summon_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_event(record: cave(near()), stored: [])
  let #(state, taken) =
    spawns.arrive(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [first, _] = spawns.starts(taken) as "two creatures were started"
  let second_unit = unit_of(state, -2)
  let #(state, refused) =
    spawns.creature_not_started(
      state:,
      at_ms: 6100,
      watch: first.0,
      reason: "no room",
    )
  // The run is dropped: the player is told to drop the event and the other creature goes.
  let assert [Left(..)] = news_of.noticed_to(refused, state, 1)
    as "the player is told the leave"
  assert retired(refused) == [second_unit]
  assert support.logs_of(step: refused, level: LogError) |> list.length == 2
    as "one line for the creature and one for the run"
  assert spawns.dormant(state, -1)
}

/// Event 262 using the two stored beasts that stand 5 and 10 metres east.
fn stored_cave() -> Record {
  let record = cave(near())
  records.record(
    event_id: 262,
    start: record.start,
    goals: record.goals,
    units: list.map(record.units, fn(unit) {
      UnitRecord(..unit, origin: Stored)
    }),
  )
}

pub fn a_slain_stored_creature_that_stands_again_is_not_marked_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = [
    spawn_support.battle_beast(number: 1, x: 5.0),
    spawn_support.battle_beast(number: 2, x: 10.0),
  ]
  use state <- on_event(record: stored_cave(), stored:)
  let #(state, joined) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [first, _] = spawns.starts(joined) as "both stored beasts start"
  let #(state, _) = spawns.ready(state:, at_ms: 6000, connection: 1)
  let #(state, pictured_first) = pictured(state, 6100, 1, 1)
  assert marks(pictured_first, state, 1) == [unit_of(state, 1)]
  // The player kills the first, which counts, and its spawn's creature comes back while
  // the run goes on: it is no target.
  let #(state, _) =
    news_of.relay_kill(
      state:,
      at_ms: 7000,
      spawn: 1,
      connection: 1,
      creature_id: beast,
      faction_id: 219,
    )
  let #(state, _) = spawns.slay(state:, at_ms: 7000, spawn: 1)
  let #(state, waiting) =
    spawns.creature_ended(state:, at_ms: 8000, watch: first.0)
  let assert [#(timer, _)] = spawns.timers(waiting) as "the respawn is set"
  let #(state, _) =
    spawns.feed(
      state:,
      at_ms: 68_000,
      event: OwnEvent(ServiceTimerFired(timer: TimerId(timer))),
    )
  let #(state, again) = pictured(state, 68_100, 1, 1)
  assert marks(again, state, 1) == []
}

pub fn a_run_with_a_refused_first_creature_keeps_none_and_no_join_test() -> Nil {
  use <- owned_test.run(60_000)
  // Three brought units, the first of a creature no Creature2 row holds.
  let record =
    records.record(
      event_id: 262,
      start: near(),
      goals: [records.goal(1020, step: 1)],
      units: list.append(
        records.brought(1020, creature: 999_999, from: 1, count: 1),
        records.brought(1020, creature: beast, from: 2, count: 2),
      ),
    )
  use state <- on_event(record:, stored: [])
  let #(state, taken) =
    spawns.arrive(state:, at_ms: 6000, connection: 1, x: 0.0)
  assert list.length(spawns.starts(taken)) == list.length(retired(taken))
    as "no creature of the run stays"
  let joins =
    list.filter(news_of.noticed_to(taken, state, 1), fn(news) {
      case news {
        Joined(..) -> True
        _ -> False
      }
    })
  assert joins == [] as "nobody is told it takes part"
}

pub fn a_stored_creature_that_fails_to_start_is_down_for_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = spawn_support.battle_beast(number: 1, x: 5.0)
  use state <- on_event(record: ascendant(), stored: [stored])
  let #(state, joined) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [first] = spawns.starts(joined) as "the stored beast starts"
  let #(state, _) = spawns.ready(state:, at_ms: 6000, connection: 1)
  let #(state, refused) =
    spawns.creature_not_started(
      state:,
      at_ms: 6100,
      watch: first.0,
      reason: "no room",
    )
  // After the event's rest the player still stands there, and no run starts: it could
  // not be won.
  let assert [#(timer, _)] =
    list.filter(spawns.timers(refused), fn(timer) { timer.1 == 300_000 })
    as "the event rests"
  let #(state, rested) =
    spawns.feed(
      state:,
      at_ms: 306_100,
      event: OwnEvent(ServiceTimerFired(timer: TimerId(timer))),
    )
  assert news_of.noticed_to(rested, state, 1) == []
}
