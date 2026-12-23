//// The public events the server reads from the client's own tables. Expected values come
//// from the rows: PublicEvent 401 (World 51, type 0, no anchor of its own), its
//// PublicEventObjective rows 1665 and 1666, TargetGroup 6490 and the groups it names, and
//// WorldLocation2 18766.

import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId, UnitRaceId,
  WorldId, WorldLocation2Id,
}
import genesis_prime/data/table/public_event as public_event_table
import genesis_prime/data/world/public_event.{
  type Event, Anchor, KillTargetGroup, TimedWin, WorldEvent,
}
import genesis_prime/data/world/target_group
import gleam/int
import gleam/list
import gleam/option
import support/client_tables
import tools/owned_test
import unitest

/// A creature of this id and faction, with no race and no set.
fn creature(creature_id: Int, faction_id: Int) -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(creature_id),
    faction_id: Faction2Id(faction_id),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}

fn event_401(events: List(Event)) -> Event {
  let assert Ok(event) =
    list.find(events, fn(event) { event.id == PublicEventId(401) })
    as "World 51 holds event 401"
  event
}

pub fn the_client_rows_give_event_401_its_two_objectives_and_anchor_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let event =
    event_401(public_event.of_world(
      tables: client_tables.shared(),
      world_id: 51,
    ))
  assert event.event_type == WorldEvent
  assert event.parent == 0
  assert event.live_event == 0
  assert event.min_level == 0
  assert event.failure_time_ms == 0
  // The event names no place, so it stands at its first objective's: position0 and
  // position2 are the ground's axes.
  assert event.anchor
    == option.Some(Anchor(
      world_location: WorldLocation2Id(18_766),
      x: 3733.80859375,
      z: 225.76815795898438,
      radius: 375.0,
    ))
  let assert [kill, timed] = event.objectives
  assert kill.id == PublicEventObjectiveId(1665)
  assert #(kill.flags, kill.team, kill.parent, kill.live_event)
    == #(0x4010, 1, 0, 0)
  assert #(kill.needed, kill.failure_time_ms, kill.world_location)
    == #(25, 0, option.Some(WorldLocation2Id(18_766)))
  let assert KillTargetGroup(targets:) = kill.objective_type
  // Factions 874 and 875 and Creature2 24066, and no other.
  list.each(
    [
      #(creature(24_039, 874), True),
      #(creature(24_040, 875), True),
      #(creature(24_066, 1), True),
      #(creature(1, 1), False),
    ],
    fn(row) {
      let #(unit, expected) = row
      assert target_group.holds(tree: targets, unit:) == expected
        as int.to_string(unit.creature_id.value)
    },
  )
  assert timed.id == PublicEventObjectiveId(1666)
  assert timed.objective_type == TimedWin
  assert #(timed.flags, timed.team, timed.needed, timed.failure_time_ms)
    == #(0x05, 1, 1, 30_000)
}

pub fn every_world_with_public_events_loads_them_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = public_event_table.all(tables)
  let worlds =
    list.map(rows, fn(row) { public_event_table.world_id(row) }) |> list.unique
  assert worlds != []
  list.each(worlds, fn(world) {
    let WorldId(world_id) = world
    let expected =
      list.filter(rows, fn(row) { row.world_id == world_id })
      |> list.map(fn(row) { row.id })
      |> list.sort(int.compare)
    let loaded =
      public_event.of_world(tables:, world_id:)
      |> list.map(fn(event) { event.id.value })
    assert loaded == expected as int.to_string(world_id)
  })
}
