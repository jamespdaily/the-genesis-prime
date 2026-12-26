//// Records of public events for the tests of their rule and of the map, each as the
//// server's content gives it for the event of the client's rows. The units' places are
//// made up: what the rule counts is their numbers, creatures and goals.

import genesis_prime/data/table/id.{
  Creature2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/world/public_event.{
  type Circle, type Event, type GoalRecord, type Record, type Start,
  type UnitRecord, Area, Brought, Circle, GoalRecord, Record, UnitRecord,
}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import gleam/list
import gleam/option.{None}
import support/fixture_tables

/// The record of PublicEvent 401 ("Zombie Invasion") around WorldLocation2 18766: it counts
/// the world's zombies, and its timed win is not waited for.
pub fn zombie_invasion() -> Record {
  record(
    event_id: 401,
    start: Area(Circle(x: 3733.80859375, z: 225.76815795898438, radius: 375.0)),
    goals: [goal(1665, step: 1), bonus(1666, step: 1)],
    units: [],
  )
}

/// `zombie_invasion` with its area moved to the world's origin, where a test that moves
/// the event's anchor there stands its players.
pub fn zombie_invasion_at_origin() -> Record {
  Record(
    ..zombie_invasion(),
    start: Area(Circle(x: 0.0, z: 0.0, radius: 375.0)),
  )
}

/// The event of the client's rows.
pub fn event(id: Int) -> Event {
  let assert [event] =
    public_event.of_ids(tables: fixture_tables.shared(), ids: [
      PublicEventId(id),
    ])
    as "the fixture holds the event"
  event
}

/// A circle of 100 around the world's origin.
pub fn here() -> Circle {
  Circle(x: 0.0, z: 0.0, radius: 100.0)
}

/// A record that rests 300,000 ms.
pub fn record(
  event_id event_id: Int,
  start start: Start,
  goals goals: List(GoalRecord),
  units units: List(UnitRecord),
) -> Record {
  Record(
    event_id: PublicEventId(event_id),
    start:,
    rest_ms: 300_000,
    goals:,
    units:,
  )
}

/// A goal the event waits for.
pub fn goal(objective_id: Int, step step: Int) -> GoalRecord {
  GoalRecord(
    objective_id: PublicEventObjectiveId(objective_id),
    step:,
    needed: True,
    may_fail: False,
  )
}

/// A goal the event does not wait for, and goes on without.
pub fn bonus(objective_id: Int, step step: Int) -> GoalRecord {
  GoalRecord(
    objective_id: PublicEventObjectiveId(objective_id),
    step:,
    needed: False,
    may_fail: True,
  )
}

/// `count` creatures brought for the objective, numbered from `from`.
pub fn brought(
  objective_id: Int,
  creature creature_id: Int,
  from from: Int,
  count count: Int,
) -> List(UnitRecord) {
  int_range(from, count)
  |> list.map(fn(number) {
    UnitRecord(
      number:,
      objective_id: PublicEventObjectiveId(objective_id),
      creature_id: Creature2Id(creature_id),
      origin: Brought,
      x: 0.0,
      y: 0.0,
      z: 0.0,
      facing: 0.0,
      faction_id: None,
    )
  })
}

fn int_range(from: Int, count: Int) -> List(Int) {
  list.repeat(Nil, count)
  |> list.index_map(fn(_, index) { from + index })
}

/// The unit address of player `number` in the tests of the event rule, which reads an
/// address as a name alone.
pub fn address(number: Int) -> UnitAddress {
  unit_address.issue(
    map: MapId(world_id: 22, instance: 0),
    incarnation: 1,
    number:,
    rank: number,
  )
}
