//// An open-world event run by its record, as the pure rule of the map it is: inputs and a
//// time in, what the map is to do out. The events are the client's rows of the fixture, and
//// the records are written here (`support/event_record_support`): what the server's content
//// gives for every event is `shared/public_event/records_test`.

import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Failed, Succeeded,
}
import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId, PublicEventId,
  PublicEventObjectiveId,
}
import genesis_prime/data/world/public_event.{
  type Event, type Record, Area, Clock, Record, Stored, StoredElseBrought,
  UnitRecord,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{
  type Effect, type Input, type Key, type State, Began, Camped, Due, Key, Killed,
  Loaded, Moved, RemoveUnit, Removed, RunDropped, SpawnUnit, Tell, UnitLost,
  UnitNotStarted, UnitSlain, UseStored,
} as events
import genesis_prime/shared/public_event/news.{
  type News, Ended, Joined, ObjectiveChanged,
}
import genesis_prime/shared/public_event/records.{GoalRow, RunRow, UnitRow}
import genesis_prime/shared/unit/player_faction.{
  type PlayerFaction, Dominion, Exile,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import qcheck
import support/event_record_support as record_of
import support/fixture_tables
import support/place_support
import support/planted_table
import support/public_event_support as news_of
import tools/owned_test

/// The place `east` of the records' circle's centre.
fn at(east: Float) -> Place {
  place_support.at(world_id: 22, world_zone_id: 1, x: east, y: 0.0, z: 0.0)
}

fn in_zone(world_zone_id: Int) -> Place {
  place_support.at(world_id: 22, world_zone_id:, x: 0.0, y: 0.0, z: 0.0)
}

fn map_of(event: Event, record: Record) -> State {
  events.new(
    tables: fixture_tables.shared(),
    events: [event],
    records: [record],
    stored: [],
    found: set.new(),
  )
}

/// A map that stores the record's every unit that is a stored creature's.
fn map_storing(event: Event, record: Record) -> State {
  events.new(
    tables: fixture_tables.shared(),
    events: [event],
    records: [record],
    stored: [],
    found: set.from_list(
      list.map(record.units, fn(unit) { #(event.id, unit.number) }),
    ),
  )
}

fn arrives(number: Int, place: Place, faction: PlayerFaction) -> Input {
  Loaded(player: record_of.address(number), place:, faction:)
}

/// Player 1, ready at the centre.
fn arrived() -> Input {
  arrives(1, at(0.0), Exile)
}

fn step(state: State, at_ms: Int, input: Input) -> #(State, List(Effect)) {
  news_of.effects_of(state, [#(at_ms, input)])
}

/// The state after the inputs, each at its time.
fn after(state: State, inputs: List(#(Int, Input))) -> State {
  news_of.effects_of(state, inputs).0
}

/// What the input at `at_ms` asks of the map.
fn asks(state: State, at_ms: Int, input: Input) -> List(Effect) {
  step(state, at_ms, input).1
}

/// The numbers of the units the effects bring.
fn brought(effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      SpawnUnit(key:, ..) -> Ok(key.unit)
      _ -> Error(Nil)
    }
  })
}

/// The numbers of the stored units the effects take up.
fn used(effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      UseStored(key:) -> Ok(key.unit)
      _ -> Error(Nil)
    }
  })
}

/// The numbers of the units the effects let go of.
fn let_go(effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      RemoveUnit(key:) -> Ok(key.unit)
      _ -> Error(Nil)
    }
  })
}

fn dropped(effects: List(Effect)) -> Bool {
  list.any(effects, fn(effect) {
    case effect {
      RunDropped(..) -> True
      _ -> False
    }
  })
}

/// Whether player `number` is told of a join.
fn joins(effects: List(Effect), number: Int) -> Bool {
  list.any(told(effects, number), fn(news) {
    case news {
      Joined(..) -> True
      _ -> False
    }
  })
}

fn told(effects: List(Effect), number: Int) -> List(News) {
  list.key_filter(news_of.told(effects), record_of.address(number))
}

/// Each objective change player `number` is told: the objective, its status, its count and
/// its dynamic required count.
fn changes(
  effects: List(Effect),
  number: Int,
) -> List(#(Int, PublicEventObjectiveStatus, Int, Int)) {
  list.filter_map(told(effects, number), fn(news) {
    case news {
      ObjectiveChanged(objective:) ->
        Ok(#(
          objective.id.value,
          objective.status,
          objective.count,
          objective.dynamic_required,
        ))
      _ -> Error(Nil)
    }
  })
}

/// The objectives player `number` joins to: each with its count and dynamic required count.
fn joined_to(effects: List(Effect), number: Int) -> List(#(Int, Int, Int)) {
  list.flat_map(told(effects, number), fn(news) {
    case news {
      Joined(snapshot:) ->
        list.map(snapshot.objectives, fn(objective) {
          #(objective.id.value, objective.count, objective.dynamic_required)
        })
      _ -> []
    }
  })
}

/// Whether each event end player `number` is told was a win.
fn ends(effects: List(Effect), number: Int) -> List(Bool) {
  list.filter_map(told(effects, number), fn(news) {
    case news {
      Ended(end:) -> Ok(end.won)
      _ -> Error(Nil)
    }
  })
}

/// The unit `unit` of run `run` of the event.
fn key(event_id: Int, run: Int, unit: Int) -> Key {
  Key(PublicEventId(event_id), run, unit)
}

/// The kills of the event's first run's units `from` to `to`, all at `at_ms`.
fn slain(event_id: Int, from: Int, to: Int, at_ms: Int) -> List(#(Int, Input)) {
  int.range(from:, to: to + 1, with: [], run: fn(inputs, unit) {
    [#(at_ms, UnitSlain(key(event_id, 1, unit))), ..inputs]
  })
  |> list.reverse
}

/// Event 262, a hidden cave: one Exterminate of six creatures, in an event that fails after
/// 600,000 ms.
fn cave() -> Record {
  record_of.record(
    event_id: 262,
    start: Area(record_of.here()),
    goals: [record_of.goal(1020, step: 1)],
    units: record_of.brought(1020, creature: 34_966, from: 1, count: 6),
  )
}

fn cave_map() -> State {
  map_of(record_of.event(262), cave())
}

/// Event 238 with its one stored creature, of this origin.
fn ascendant(origin: public_event.Origin) -> Record {
  record_of.record(
    event_id: 238,
    start: Area(record_of.here()),
    goals: [record_of.goal(946, step: 1)],
    units: record_of.brought(946, creature: 33_162, from: 1, count: 1)
      |> list.map(fn(unit) { UnitRecord(..unit, origin:) }),
  )
}

/// The record the content makes of event 569's rows: a zone's, so every zone inside its
/// own starts it.
fn hideout() -> Record {
  let assert Ok([record]) =
    records.select(
      runs: [
        RunRow(
          public_event_id: 569,
          start_kind: "zone",
          world_zone_id: Some(4062),
          x: None,
          y: None,
          z: None,
          radius: None,
          first_after_ms: None,
          every_ms: None,
          rest_ms: 300_000,
        ),
      ],
      goals: [GoalRow(569, 2599, step: 1, needed: True, may_fail: False)],
      units: list.map([1, 2, 3, 4, 5, 6], fn(number) {
        UnitRow(569, number, 2599, 58_421, "spawned", 0.0, 0.0, 0.0, 0.0, None)
      }),
      tables: fixture_tables.shared(),
    )
    as "the client's rows take event 569's record"
  record
}

pub fn an_event_starts_by_its_record_test() -> Nil {
  use <- owned_test.run(10_000)
  // An area: inside its radius, and not beyond it.
  assert brought(asks(cave_map(), 0, arrived())) == [1, 2, 3, 4, 5, 6]
  assert joins(asks(cave_map(), 0, arrives(1, at(100.0), Exile)), 1)
  assert brought(asks(cave_map(), 0, arrives(1, at(110.0), Exile))) == []
  // A zone, and a zone inside it (WorldZone 4063, whose parent is 4062).
  let zone = map_of(record_of.event(569), hideout())
  assert joins(asks(zone, 0, arrives(1, in_zone(4062), Exile)), 1) as "the zone"
  assert joins(asks(zone, 0, arrives(1, in_zone(4063), Exile)), 1)
    as "a child of the zone"
  assert !joins(asks(zone, 0, arrives(1, in_zone(4057), Exile)), 1)
    as "another zone"
  // A clock: not on arrival, at its time with a player on the map, and not without one.
  let clock =
    map_of(
      record_of.event(262),
      Record(
        ..cave(),
        start: Clock(
          record_of.here(),
          first_after_ms: 600_000,
          every_ms: 1_500_000,
        ),
      ),
    )
  let clock = after(clock, [#(0, Began)])
  assert events.next_deadline(clock) == Some(600_000)
  let clock = after(clock, [#(1000, arrived())])
  assert !joins(asks(clock, 2000, Moved(record_of.address(1), at(0.0))), 1)
  let #(_, struck) =
    step(clock, 600_000, Due([#(record_of.address(1), at(0.0))]))
  assert brought(struck) == [1, 2, 3, 4, 5, 6]
  assert joins(struck, 1)
  let #(empty, struck) = step(clock, 600_000, Due([]))
  assert struck == [] as "no player, no run"
  assert events.next_deadline(empty) == Some(2_100_000)
  // A stored creature that was slain, its corpse still there: no run until it stands.
  let down =
    map_storing(record_of.event(238), ascendant(Stored))
    |> events.stored(PublicEventId(238), 1, down: True)
  assert asks(down, 0, arrived()) |> joins(1) == False
  let up = events.stored(down, PublicEventId(238), 1, down: False)
  assert used(asks(up, 0, arrived())) == [1]
  // A stored creature the event can bring in its place: it starts, and brings one.
  let either = map_storing(record_of.event(238), ascendant(StoredElseBrought))
  assert used(asks(either, 0, arrived())) == [1]
  let slain_first = events.stored(either, PublicEventId(238), 1, down: True)
  assert brought(asks(slain_first, 0, arrived())) == [1]
  // With no stored creature in the map at all, the event does not run here.
  assert events.is_empty(map_of(record_of.event(238), ascendant(Stored)))
}

pub fn an_event_starts_once_for_two_arrivals_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) = step(cave_map(), 1000, arrived())
  let #(_, second) = step(state, 1000, arrives(2, at(5.0), Exile))
  assert brought(first) == [1, 2, 3, 4, 5, 6]
  assert brought(second) == []
  assert joins(second, 2)
}

pub fn a_goals_units_are_asked_for_when_it_opens_test() -> Nil {
  use <- owned_test.run(10_000)
  // Event 142 is three goals in order: the second's units come with its step.
  let resistance =
    map_of(
      record_of.event(142),
      record_of.record(
        event_id: 142,
        start: Area(record_of.here()),
        goals: [
          record_of.goal(773, step: 1),
          record_of.goal(774, step: 2),
          record_of.goal(308, step: 3),
        ],
        units: list.flatten([
          record_of.brought(773, creature: 31_895, from: 1, count: 5),
          record_of.brought(774, creature: 31_864, from: 6, count: 8),
          record_of.brought(308, creature: 31_792, from: 14, count: 1),
        ]),
      ),
    )
  let #(state, first) = step(resistance, 0, arrived())
  assert brought(first) == [1, 2, 3, 4, 5]
  let state = after(state, slain(142, 1, 4, 1000))
  let #(_, last) = step(state, 1000, UnitSlain(key(142, 1, 5)))
  assert brought(last) == [6, 7, 8, 9, 10, 11, 12, 13]
  assert changes(last, 1) == [#(773, Succeeded, 5, 0), #(774, Active, 0, 0)]
  // A wave of event 100: the next comes when the last of it is slain.
  let arena =
    map_of(
      record_of.event(100),
      record_of.record(
        event_id: 100,
        start: Area(record_of.here()),
        goals: [
          record_of.bonus(255, step: 1),
          record_of.goal(341, step: 1),
          record_of.goal(342, step: 2),
        ],
        units: list.append(
          record_of.brought(341, creature: 11_791, from: 1, count: 2),
          record_of.brought(342, creature: 11_791, from: 3, count: 2),
        ),
      ),
    )
  let #(state, first) = step(arena, 0, arrived())
  assert brought(first) == [1, 2]
  let #(state, one) = step(state, 1000, UnitSlain(key(100, 1, 1)))
  assert brought(one) == []
  let #(_, two) = step(state, 1000, UnitSlain(key(100, 1, 2)))
  assert brought(two) == [3, 4]
}

pub fn a_slain_unit_counts_once_test() -> Nil {
  use <- owned_test.run(10_000)
  // A brought unit counts whoever struck it.
  let #(state, _) = step(cave_map(), 0, arrived())
  let strike = fn(by) {
    Killed(
      by: record_of.address(by),
      unit: creature(),
      key: Some(key(262, 1, 1)),
    )
  }
  let state = after(state, [#(100, strike(1))])
  let #(state, counted) = step(state, 100, UnitSlain(key(262, 1, 1)))
  assert changes(counted, 1) == [#(1020, Active, 5, 0)] as "by a participant"
  let #(state, again) = step(state, 200, UnitSlain(key(262, 1, 1)))
  assert again == [] as "the same unit again"
  let state = after(state, [#(300, strike(3))])
  let #(_, outside) = step(state, 300, UnitSlain(key(262, 1, 2)))
  assert changes(outside, 1) == [#(1020, Active, 4, 0)] as "by someone outside"
  // A borrowed unit counts only when a participant struck.
  let borrowed = map_storing(record_of.event(238), ascendant(Stored))
  let #(state, _) = step(borrowed, 0, arrived())
  let strike = fn(by) {
    Killed(
      by: record_of.address(by),
      unit: creature(),
      key: Some(key(238, 1, 1)),
    )
  }
  let #(state, died) = step(state, 100, UnitSlain(key(238, 1, 1)))
  assert died == []
  let #(state, outside) = step(state, 100, strike(3))
  assert outside == [] as "by someone outside"
  let #(_, participant) = step(state, 200, strike(1))
  assert changes(participant, 1) == [#(946, Succeeded, 1, 0)]
  assert ends(participant, 1) == [True]
}

/// A creature no objective's group holds.
fn creature() -> target_group.Unit {
  target_group.Unit(
    creature_id: id.Creature2Id(1),
    faction_id: id.Faction2Id(1),
    unit_race_id: id.UnitRaceId(0),
    set_id: 0,
  )
}

pub fn each_goal_type_counts_its_own_units_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each row: the event, a goal of the type, its creature, and a creature its group or its
  // goal does not take.
  list.each(
    [
      #("type 0", 864, 5087, 72_240, 10_788),
      #("type 1", 588, 2657, 36_135, 36_135),
      #("type 8", 520, 2300, 26_325, 26_325),
      #("type 14", 865, 5090, 72_241, 10_788),
      #("type 15", 147, 319, 10_788, 10_788),
      #("type 20", 262, 1020, 34_966, 34_966),
    ],
    fn(row) {
      let #(name, event_id, objective_id, own, other) = row
      // Unit 1 is the goal's own; unit 2 is asked for with no goal of the record's, or is
      // no creature of the group.
      let other_goal = case other == own {
        True -> 9999
        False -> objective_id
      }
      let record =
        record_of.record(
          event_id:,
          start: Area(record_of.here()),
          goals: [record_of.goal(objective_id, step: 1)],
          units: list.append(
            record_of.brought(objective_id, creature: own, from: 1, count: 1),
            record_of.brought(other_goal, creature: other, from: 2, count: 1),
          ),
        )
      let #(state, _) =
        step(map_of(record_of.event(event_id), record), 0, arrived())
      let objective = PublicEventObjectiveId(objective_id)
      assert events.marks(state, key(event_id, 1, 1))
        == Ok(#(PublicEventId(event_id), [objective]))
        as name
      assert events.marks(state, key(event_id, 1, 2))
        |> marks_nothing(event_id)
        as name
      let #(_, slew) = step(state, 100, UnitSlain(key(event_id, 1, 1)))
      assert list.map(changes(slew, 1), fn(change) { change.0 })
        == [objective_id]
        as name
    },
  )
}

/// Whether the unit's marks name no objective, or the unit was never asked for.
fn marks_nothing(
  marks: Result(#(PublicEventId, List(PublicEventObjectiveId)), Nil),
  event_id: Int,
) -> Bool {
  case marks {
    Ok(#(id, objectives)) -> id == PublicEventId(event_id) && objectives == []
    Error(Nil) -> True
  }
}

pub fn both_teams_goals_move_together_test() -> Nil {
  use <- owned_test.run(10_000)
  // Event 864: the same kill for team 3, the Exiles', and team 2, the Dominion's.
  let sarod =
    map_of(
      record_of.event(864),
      record_of.record(
        event_id: 864,
        start: Area(record_of.here()),
        goals: [
          record_of.goal(5087, step: 1),
          record_of.goal(5088, step: 1),
        ],
        units: record_of.brought(5087, creature: 72_240, from: 1, count: 1),
      ),
    )
  let #(state, first) = step(sarod, 0, arrived())
  assert joined_to(first, 1) == [#(5087, 0, 0)]
  let #(state, second) = step(state, 0, arrives(2, at(1.0), Dominion))
  assert joined_to(second, 2) == [#(5088, 0, 0)]
  let #(_, slew) = step(state, 100, UnitSlain(key(864, 1, 1)))
  assert changes(slew, 1) == [#(5087, Succeeded, 1, 0)]
  assert changes(slew, 2) == [#(5088, Succeeded, 1, 0)]
  assert ends(slew, 1) == [True]
  assert ends(slew, 2) == [True]
}

pub fn a_goal_sends_what_the_tracker_reads_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each row: the event, the goal, its creature, the units, what a join sends and what one
  // kill sends, each as a count and a dynamic required count.
  list.each(
    [
      // An Exterminate with no count sends how many are left.
      #("20, no count", 262, 1020, 34_966, 6, #(6, 0), #(5, 0)),
      // One with a count sends how many are done.
      #("20 with a count", 439, 1724, 34_966, 20, #(0, 0), #(1, 0)),
      // With type flag 2 the client draws a bar of the server's own total.
      #("flag 2", 537, 2445, 56_425, 6, #(6, 6), #(5, 6)),
      // A type 8 with no count sends the total.
      #("type 8", 548, 2465, 56_325, 6, #(0, 6), #(1, 6)),
    ],
    fn(row) {
      let #(name, event_id, objective_id, creature, count, joining, killed) =
        row
      let record =
        record_of.record(
          event_id:,
          start: Area(record_of.here()),
          goals: [record_of.goal(objective_id, step: 1)],
          units: record_of.brought(objective_id, creature:, from: 1, count:),
        )
      let #(state, first) =
        step(map_of(record_of.event(event_id), record), 0, arrived())
      assert joined_to(first, 1) == [#(objective_id, joining.0, joining.1)]
        as name
      let #(_, slew) = step(state, 100, UnitSlain(key(event_id, 1, 1)))
      assert changes(slew, 1) == [#(objective_id, Active, killed.0, killed.1)]
        as name
    },
  )
}

pub fn an_event_is_won_by_its_goals_test() -> Nil {
  use <- owned_test.run(10_000)
  // A goal with flag 0x10 (255, event 100's timed win) ends the event with waves left.
  let arena =
    record_of.record(
      event_id: 100,
      start: Area(record_of.here()),
      goals: [
        record_of.bonus(255, step: 1),
        record_of.goal(341, step: 1),
        record_of.goal(342, step: 2),
      ],
      units: list.append(
        record_of.brought(341, creature: 11_791, from: 1, count: 2),
        record_of.brought(342, creature: 11_791, from: 3, count: 2),
      ),
    )
  let state = after(map_of(record_of.event(100), arena), [#(0, arrived())])
  let #(_, timed) = step(state, 600_000, Due([]))
  assert ends(timed, 1) == [True] as "the winning goal succeeded"
  // With no such goal, every goal it waits for must succeed.
  let waves = Record(..arena, goals: list.drop(arena.goals, 1))
  let state = after(map_of(record_of.event(100), waves), [#(0, arrived())])
  let #(state, first) = news_of.effects_of(state, slain(100, 1, 2, 1000))
  assert ends(first, 1) == [] as "a wave is left"
  let #(_, last) = news_of.effects_of(state, slain(100, 3, 4, 2000))
  assert ends(last, 1) == [True]
  // A goal with flag 0x04 (949) left open does not hold a win back. Event 238's kill is
  // edited to lose its flag 0x10, since no row of these events has an optional goal and
  // no winning one.
  use tables <- fixture_tables.changed(
    table: "PublicEventObjective",
    id: 946,
    with: [
      #("publicEventObjectiveFlags", planted_table.Integer(0x400)),
    ],
  )
  let assert [event] = public_event.of_ids(tables:, ids: [PublicEventId(238)])
    as "the tables hold event 238"
  let record =
    Record(..ascendant(Stored), goals: [
      record_of.goal(946, step: 1),
      record_of.goal(949, step: 1),
    ])
  let state =
    events.new(
      tables:,
      events: [event],
      records: [record],
      stored: [],
      found: set.from_list([#(event.id, 1)]),
    )
  let state = after(state, [#(0, arrived())])
  let #(_, won) =
    step(
      state,
      100,
      Killed(
        by: record_of.address(1),
        unit: creature(),
        key: Some(key(238, 1, 1)),
      ),
    )
  assert ends(won, 1) == [True]
}

pub fn an_event_fails_at_its_failure_time_test() -> Nil {
  use <- owned_test.run(10_000)
  // The event's own time: PublicEvent 262 allows 600,000 ms.
  let #(state, _) = step(cave_map(), 0, arrived())
  assert events.next_deadline(state) == Some(600_000)
  let #(state, early) = step(state, 599_999, Due([]))
  assert early == []
  let #(_, late) = step(state, 600_000, Due([]))
  assert ends(late, 1) == [False]
  assert let_go(late) == [1, 2, 3, 4, 5, 6]
  // A main goal's time: objective 2300 allows 300,000 ms.
  let hunt =
    record_of.record(
      event_id: 520,
      start: Area(record_of.here()),
      goals: [record_of.goal(2300, step: 1)],
      units: record_of.brought(2300, creature: 26_325, from: 1, count: 1),
    )
  let #(state, _) = step(map_of(record_of.event(520), hunt), 0, arrived())
  let #(_, late) = step(state, 300_000, Due([]))
  assert changes(late, 1) == [#(2300, Failed, 0, 0)]
  assert ends(late, 1) == [False]
  // The last kill in the same moment comes too late.
  let #(_, same) = step(state, 300_000, UnitSlain(key(520, 1, 1)))
  assert ends(same, 1) == [False]
  let #(_, before) = step(state, 299_999, UnitSlain(key(520, 1, 1)))
  assert ends(before, 1) == [True]
  // A goal that may fail: 773 allows 90,000 ms, and the event goes on without it.
  let resistance =
    record_of.record(
      event_id: 142,
      start: Area(record_of.here()),
      goals: [
        record_of.bonus(773, step: 1),
        record_of.goal(774, step: 1),
      ],
      units: list.append(
        record_of.brought(773, creature: 31_895, from: 1, count: 5),
        record_of.brought(774, creature: 31_864, from: 6, count: 8),
      ),
    )
  let #(state, _) = step(map_of(record_of.event(142), resistance), 0, arrived())
  let #(_, late) = step(state, 90_000, Due([]))
  assert changes(late, 1) == [#(773, Failed, 0, 0)]
  assert ends(late, 1) == []
}

pub fn an_ended_event_leaves_no_creature_test() -> Nil {
  use <- owned_test.run(10_000)
  let all = [1, 2, 3, 4, 5, 6]
  let #(state, _) = step(cave_map(), 0, arrived())
  // Won.
  let #(_, won) = news_of.effects_of(state, slain(262, 1, 6, 1000))
  assert let_go(won) == all
  // Failed.
  assert let_go(asks(state, 600_000, Due([]))) == all
  // Empty for 3 minutes: dropped, and it may start again at once.
  let left = after(state, [#(1000, Removed(record_of.address(1), Camped))])
  let #(left, gone) = step(left, 181_000, Due([]))
  assert let_go(gone) == all
  let #(_, again) = step(left, 181_000, arrived())
  assert brought(again) == all
  // A stored creature is taken up, never brought, and let go of like the others: it stays
  // in the world.
  let borrowed = map_storing(record_of.event(238), ascendant(Stored))
  let #(state, first) = step(borrowed, 0, arrived())
  assert used(first) == [1]
  assert brought(first) == []
  let #(_, won) =
    step(
      state,
      100,
      Killed(
        by: record_of.address(1),
        unit: creature(),
        key: Some(key(238, 1, 1)),
      ),
    )
  assert let_go(won) == [1]
}

pub fn a_lost_event_creature_comes_back_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = step(cave_map(), 0, arrived())
  let #(state, lost) = step(state, 100, UnitLost(key(262, 1, 1)))
  assert brought(lost) == [1]
  // A unit already counted is not brought again, and stays counted.
  let #(state, counted) = step(state, 200, UnitSlain(key(262, 1, 2)))
  assert changes(counted, 1) == [#(1020, Active, 5, 0)]
  let #(state, after_kill) = step(state, 200, UnitLost(key(262, 1, 2)))
  assert after_kill == []
  // A second loss of the same unit drops the run.
  let #(state, twice) = step(state, 300, UnitLost(key(262, 1, 1)))
  assert dropped(twice)
  assert let_go(twice) == [1, 2, 3, 4, 5, 6]
  assert list.length(told(twice, 1)) == 1
  assert events.next_deadline(state) == Some(300_300)
}

pub fn a_refused_event_creature_drops_the_run_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = step(cave_map(), 0, arrived())
  let #(state, refused) = step(state, 100, UnitNotStarted(key(262, 1, 3)))
  assert dropped(refused)
  assert let_go(refused) == [1, 2, 3, 4, 5, 6]
  // The event rests before it is tried again.
  let #(state, resting) = step(state, 1000, arrives(2, at(0.0), Exile))
  assert brought(resting) == []
  let #(_, again) = step(state, 300_100, arrives(3, at(0.0), Exile))
  assert brought(again) == [1, 2, 3, 4, 5, 6]
}

pub fn an_old_runs_creature_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = step(cave_map(), 0, arrived())
  let state = after(state, [#(100, UnitNotStarted(key(262, 1, 1)))])
  let #(state, anew) = step(state, 400_000, arrives(2, at(0.0), Exile))
  assert run_of(anew, 0) == 2 as "a new run's creatures are asked for"
  list.each(
    [
      #("slain", UnitSlain(key(262, 1, 1))),
      #("lost", UnitLost(key(262, 1, 2))),
      #("refused", UnitNotStarted(key(262, 1, 3))),
      #(
        "struck",
        Killed(
          by: record_of.address(2),
          unit: creature(),
          key: Some(key(262, 1, 4)),
        ),
      ),
    ],
    fn(row) {
      let #(name, input) = row
      assert asks(state, 400_100, input) == [] as name
    },
  )
  assert events.marks(state, key(262, 1, 1)) == Error(Nil)
}

/// What a property's run has seen: the units out in the world, and how many of the run's
/// are slain.
type Seen {
  Seen(out: set.Set(#(Int, Int)), slain: set.Set(Int), wrong: List(String))
}

/// An input of the property: a number picks its kind and its unit.
fn input_of(number: Int, run: Int) -> Input {
  let unit = 1 + number / 8 % 6
  case number % 8 {
    0 | 1 | 2 -> UnitSlain(key(262, run, unit))
    3 -> UnitLost(key(262, run, unit))
    4 -> arrives(1, at(0.0), Exile)
    5 -> Removed(record_of.address(1), Camped)
    6 -> UnitSlain(key(262, run - 1, unit))
    _ ->
      case unit {
        1 -> UnitNotStarted(key(262, run, unit))
        _ -> Due([#(record_of.address(1), at(0.0))])
      }
  }
}

/// The run the last units brought are of.
fn run_of(effects: List(Effect), before: Int) -> Int {
  list.fold(effects, before, fn(run, effect) {
    case effect {
      SpawnUnit(key:, ..) -> key.run
      _ -> run
    }
  })
}

fn observe(seen: Seen, effects: List(Effect), run: Int, next: Int) -> Seen {
  let slain = case next == run {
    True -> seen.slain
    False -> set.new()
  }
  let out =
    list.fold(effects, seen.out, fn(out, effect) {
      case effect {
        SpawnUnit(key:, ..) -> set.insert(out, #(key.run, key.unit))
        RemoveUnit(key:) -> set.delete(out, #(key.run, key.unit))
        Tell(..) | UseStored(..) | RunDropped(..) -> out
      }
    })
  Seen(..seen, out:, slain:)
}

pub fn any_order_of_inputs_keeps_the_count_right_test() -> Nil {
  use <- owned_test.run(60_000)
  // Every order starts from a run under way, its six creatures out.
  let #(first, brought) = step(cave_map(), 0, arrived())
  let seen =
    observe(Seen(out: set.new(), slain: set.new(), wrong: []), brought, 1, 1)
  assert set.size(seen.out) == 6
  use numbers <- qcheck.given(
    qcheck.list_from(qcheck.bounded_int(from: 0, to: 1000)),
  )
  let start = #(first, 1, seen)
  let #(_, _, seen) =
    list.index_fold(numbers, start, fn(taken, number, index) {
      let #(state, run, seen) = taken
      // Steps of 50 s reach the drop of an empty run, the failure and the rest.
      let at_ms = index * 50_000
      let input = input_of(number, run)
      let #(state, effects) = step(state, at_ms, input)
      let next = run_of(effects, run)
      let slain = case input {
        UnitSlain(key:) if key.run == next -> set.insert(seen.slain, key.unit)
        _ -> seen.slain
      }
      let seen = observe(Seen(..seen, slain:), effects, run, next)
      // Every count told is what is left of the six.
      let wrong =
        list.filter_map(changes(effects, 1), fn(change) {
          case change.2 + set.size(seen.slain) == 6 {
            True -> Error(Nil)
            False -> Ok("a count of " <> int.to_string(change.2))
          }
        })
      // No unit of a run that is over is left out in the world.
      let outlived = case set.to_list(seen.out) {
        [] -> []
        out ->
          case list.all(out, fn(unit) { unit.0 == next }) {
            True -> []
            False -> ["a unit outlived its run"]
          }
      }
      #(
        state,
        next,
        Seen(..seen, wrong: list.flatten([seen.wrong, wrong, outlived])),
      )
    })
  assert seen.wrong == []
}
