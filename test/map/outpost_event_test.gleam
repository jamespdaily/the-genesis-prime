//// The run of the expedition Outpost M-13 (the client's PublicEvent 108, World 1319) by the
//// map's event rule (`genesis_prime/map/public_event`): inputs in, what each player is told
//// out. Expected values come from these places.
////
//// - PublicEventObjective 254 (type 8, count 1, Creature2 23455 "Ransacker" Rorgh) and 256
////   (type 5, count 30, the creatures of the hive).
//// - What one death of a hive creature counts for is bezgelor's tester's: an Infector
////   (Creature2 23536, 69080) 5, a Hive Pod (23514, 69079) 3 and an Infected Miner (23500,
////   69077) 1.
//// - The order of the steps is bezgelor's, without the goals a Normal run skips. A marker is
////   the client's WorldLocation2 row of its goal: the cargo hold 33115 (radius 150), the
////   mine's mouth 17282 and the shuttle 51261. The ring at the shuttle, (-382.42, 136.91)
////   with radius 5, is bezgelor's.

import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Succeeded,
}
import genesis_prime/data/table/id.{
  Creature2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/dungeon_event.{
  type Goal, type Weighed, DungeonEvent, Named, Weighed,
}
import genesis_prime/data/world/dungeon_rows.{Selected}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{type Input, type State, Dead, UsedUnit} as events
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/shared/creature/static_object.{
  type DoorStand, DoorClosed, DoorOpen,
}
import genesis_prime/shared/public_event/news.{type News}
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import support/content_support
import support/database_support
import support/fixture_tables
import support/owned_key
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

const rorgh = 23_455

const infector = 23_536

const hive_pod = 23_514

const infected_miner = 23_500

/// The six creatures goal 256 counts, with what one death of each counts for.
fn hive() -> List(Weighed) {
  [
    #(infector, 5),
    #(hive_pod, 3),
    #(infected_miner, 1),
    #(69_080, 5),
    #(69_079, 3),
    #(69_077, 1),
  ]
  |> list.map(fn(one) { Weighed(Creature2Id(one.0), one.1) })
}

fn unit(creature_id: Int) -> target_group.Unit {
  news_of.creature(creature_id, 219)
}

fn units(creature_id: Int, count: Int) -> List(target_group.Unit) {
  list.repeat(unit(creature_id), count)
}

/// World 1319's event run with these steps, over these stored units.
fn outpost(steps: List(List(Goal)), stored: List(target_group.Unit)) -> State {
  let key = owned_key.new_fixture_key()
  content_dungeon.put(
    key:,
    selected: Selected(dungeons: [], pads: [], events: [
      DungeonEvent(
        event_id: PublicEventId(108),
        steps:,
        bonus: [],
        timer: option.None,
        medals: option.None,
        held: [],
        doors: [],
        walks: [],
        windows: [],
        waits: [],
      ),
    ]),
  )
  let tables = store.with_content(tables: fixture_tables.shared(), key:)
  events.new(
    tables:,
    events: public_event.of_world(tables:, world_id: 1319),
    records: [],
    stored: news_of.stored(stored),
    found: set.new(),
  )
}

/// Goal 254, Rorgh's death, then goal 256, the hive's, over a hive of more than 30 points.
fn at_rorgh(creatures: List(Weighed)) -> State {
  let state =
    outpost(
      [
        [
          Named(PublicEventObjectiveId(254), [Weighed(Creature2Id(rorgh), 1)]),
        ],
        [Named(PublicEventObjectiveId(256), creatures)],
      ],
      list.flatten([
        [unit(rorgh)],
        units(infector, 6),
        units(hive_pod, 5),
        units(infected_miner, 30),
        [unit(69_080), unit(69_079), unit(69_077)],
      ]),
    )
  news_of.run_at_once(state, [loaded(1)]).0
}

fn loaded(number: Int) -> Input {
  news_of.loaded(
    number,
    place_support.at(world_id: 1319, world_zone_id: 1, x: 0.0, y: 0.0, z: 0.0),
  )
}

pub fn a_kill_counts_its_creatures_weight_test() -> Nil {
  use <- owned_test.run(60_000)
  let once = list.map(hive(), fn(one) { Weighed(..one, weight: 1) })
  // Each row: the weights, the dead before the hive's goal opens, those after it, and the
  // status and count player 1 is told of last.
  [
    #("an Infector", hive(), [], [unit(infector)], #(Active, 5)),
    #("a Hive Pod", hive(), [], [unit(hive_pod)], #(Active, 3)),
    #("an Infected Miner", hive(), [], [unit(infected_miner)], #(Active, 1)),
    #(
      "their other rows",
      hive(),
      [],
      [unit(69_080), unit(69_079), unit(69_077)],
      #(Active, 9),
    ),
    #(
      "5 Infectors and 2 Hive Pods, 31 points",
      hive(),
      [],
      list.append(units(infector, 5), units(hive_pod, 2)),
      #(Succeeded, 30),
    ),
    #(
      "a death before the goal opens",
      hive(),
      [unit(hive_pod)],
      [],
      #(Active, 3),
    ),
    #(
      "a goal with no weights",
      once,
      [],
      [unit(infector), unit(hive_pod), unit(infected_miner)],
      #(Active, 3),
    ),
  ]
  |> list.each(fn(row) {
    let #(why, creatures, before, after, expected) = row
    let state = at_rorgh(creatures)
    let #(state, _) = news_of.run_at_once(state, [Dead(before)])
    let dead = list.flatten([before, [unit(rorgh)]])
    let #(state, opened) = news_of.run_at_once(state, [Dead(dead)])
    let #(_, counted) =
      news_of.run_at_once(state, [Dead(list.append(dead, after))])
    let told =
      list.append(
        news_of.told_of(opened, 1, 256),
        news_of.told_of(counted, 1, 256),
      )
    let assert Ok(last) = list.last(told) as why
    assert #(why, #(last.status, last.count)) == #(why, expected)
  })
}

pub fn a_step_needs_enough_weight_to_stand_test() -> Nil {
  use <- owned_test.run(60_000)
  [
    #("9 Hive Pods, 27 points", 9, True),
    #("10 Hive Pods, 30 points", 10, False),
  ]
  |> list.each(fn(row) {
    let #(why, pods, empty) = row
    let state =
      outpost(
        [[Named(PublicEventObjectiveId(256), hive())]],
        units(hive_pod, pods),
      )
    assert #(why, events.is_empty(state)) == #(why, empty)
  })
}

/// The first `count` stored units of these creatures, which the world must hold.
fn first(
  stored: List(target_group.Unit),
  creature_ids: List(Int),
  count: Int,
) -> List(target_group.Unit) {
  let found =
    list.filter(stored, fn(one) {
      list.contains(creature_ids, one.creature_id.value)
    })
    |> list.take(count)
  assert list.length(found) == count
    as { "stored units of " <> int.to_string(list.length(found)) }
  found
}

fn on_the_ground(x: Float, z: Float) -> Input {
  news_of.moved(
    1,
    place_support.at(world_id: 1319, world_zone_id: 1, x:, y: 0.0, z:),
  )
}

/// Each use of a unit of the list, each of another spawn.
fn uses(units: List(target_group.Unit), from spawn: Int) -> List(Input) {
  list.index_map(units, fn(unit, index) {
    UsedUnit(spawn: SpawnId(spawn + index), unit:, index:)
  })
}

/// How the goal stands in what player 1 was last told of it: its status and count.
fn stands(
  news: List(#(UnitAddress, News)),
  goal: Int,
) -> Result(#(PublicEventObjectiveStatus, Int), Nil) {
  news_of.told_of(news, 1, goal)
  |> list.last
  |> result.map(fn(one) { #(one.status, one.count) })
}

/// How the gate of the barracks stands, the one way to the mine.
fn gate(state: State) -> Result(DoorStand, Nil) {
  events.door_stand(
    doors: events.doors(state:),
    creature: Creature2Id(22_494),
    prop: 2_502_137,
  )
}

pub fn outpost_m13_goes_from_captain_milo_to_his_shuttle_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: fixture_tables.shared(),
    )
  let stored =
    content_support.units_of_world(
      rows: content_support.stored_spawns(database:),
      tables:,
      world_id: 1319,
    )
  let state =
    events.new(
      tables:,
      events: public_event.of_world(tables:, world_id: 1319),
      records: [],
      stored: news_of.stored(stored),
      found: set.new(),
    )
  assert !events.is_empty(state) as "the stored rows make a run"
  let #(state, news) = news_of.run_at_once(state, [loaded(1)])
  assert stands(news, 1441) == Ok(#(Active, 0))

  // Captain Milo (Creature2 41201).
  let #(state, news) =
    news_of.run_at_once(state, uses(first(stored, [41_201], 1), from: 1))
  assert stands(news, 1441) == Ok(#(Succeeded, 1))
  assert stands(news, 1442) == Ok(#(Active, 0))

  // Everyone in the cargo hold.
  let #(state, news) =
    news_of.run_at_once(state, [on_the_ground(9784.98, 5073.07)])
  assert stands(news, 1442) == Ok(#(Succeeded, 1))
  assert stands(news, 253) == Ok(#(Active, 0))

  // 12 marauders, and Rorgh stands from the 12th.
  let marauders = first(stored, [23_453, 23_454], 12)
  let assert [ransacker] = first(stored, [rorgh], 1)
  assert events.held(state:, unit: ransacker, spawn: SpawnId(1))
  let #(state, news) =
    news_of.run_at_once(state, [Dead(list.take(marauders, 11))])
  assert stands(news, 253) == Ok(#(Active, 11))
  assert events.held(state:, unit: ransacker, spawn: SpawnId(1))
  let #(state, news) = news_of.run_at_once(state, [Dead(marauders)])
  assert stands(news, 253) == Ok(#(Succeeded, 12))
  assert stands(news, 254) == Ok(#(Active, 0))
  assert !events.held(state:, unit: ransacker, spawn: SpawnId(1))

  let dead = list.append(marauders, [ransacker])
  let #(state, news) = news_of.run_at_once(state, [Dead(dead)])
  assert stands(news, 254) == Ok(#(Succeeded, 1))
  assert stands(news, 262) == Ok(#(Active, 0))

  // The Exit Panel, then Foreman Krause.
  let #(state, news) =
    news_of.run_at_once(state, uses(first(stored, [23_470], 1), from: 2))
  assert stands(news, 262) == Ok(#(Succeeded, 1))
  assert stands(news, 1440) == Ok(#(Active, 0))
  let #(state, news) =
    news_of.run_at_once(state, uses(first(stored, [29_468], 1), from: 3))
  assert stands(news, 1440) == Ok(#(Succeeded, 1))
  assert stands(news, 656) == Ok(#(Active, 0))

  // 10 of the dead miners.
  let miners =
    uses(
      first(
        stored,
        [29_512, 29_578, 29_579, 29_581, 29_582, 29_583, 29_585, 29_586, 29_587],
        10,
      ),
      from: 100,
    )
  let #(before_the_gate, news) =
    news_of.run_at_once(state, list.take(miners, 9))
  assert stands(news, 656) == Ok(#(Active, 9))
  let #(state, news) =
    news_of.run_at_once(before_the_gate, list.drop(miners, 9))
  assert stands(news, 656) == Ok(#(Succeeded, 10))
  assert stands(news, 1439) == Ok(#(Active, 0))

  // The Door Controls stand from this goal on, and their use opens the gate to the mine.
  let assert [controls] = first(stored, [41_221], 1)
  assert events.held(state: before_the_gate, unit: controls, spawn: SpawnId(1))
  assert !events.held(state:, unit: controls, spawn: SpawnId(1))
  assert gate(state) == Ok(DoorClosed)
  let #(state, _) = news_of.run_at_once(state, uses([controls], from: 200))
  assert gate(state) == Ok(DoorOpen)

  // The mine's mouth.
  let #(state, news) =
    news_of.run_at_once(state, [on_the_ground(-367.09, 321.73)])
  assert stands(news, 1439) == Ok(#(Succeeded, 1))
  assert stands(news, 256) == Ok(#(Active, 0))

  // 30 points of the hive: 2 Infectors, 6 Hive Pods and 2 Infected Miners.
  let hive =
    list.flatten([
      first(stored, [infector], 2),
      first(stored, [hive_pod], 6),
      first(stored, [infected_miner], 2),
    ])
  let short = list.append(dead, list.take(hive, 9))
  let #(state, news) = news_of.run_at_once(state, [Dead(short)])
  assert stands(news, 256) == Ok(#(Active, 29))
  let dead = list.append(dead, hive)
  let #(state, news) = news_of.run_at_once(state, [Dead(dead)])
  assert stands(news, 256) == Ok(#(Succeeded, 30))
  // Rorgh is dead, and the Hive Queen's goal still waits for her.
  assert stands(news, 257) == Ok(#(Active, 0))

  let #(state, news) =
    news_of.run_at_once(state, [
      Dead(list.append(dead, first(stored, [23_513], 1))),
    ])
  assert stands(news, 257) == Ok(#(Succeeded, 1))
  assert stands(news, 5134) == Ok(#(Active, 0))

  // The ring, 27.8 units from the goal's marker, ends the event, and so does the marker.
  list.each([#(-382.42, 136.91), #(-402.38, 117.48)], fn(at) {
    let #(_, news) = news_of.run_at_once(state, [on_the_ground(at.0, at.1)])
    assert stands(news, 5134) == Ok(#(Succeeded, 1))
    assert list.filter_map(news, fn(one) {
        case one.1 {
          news.Ended(end:) -> Ok(end.won)
          _ -> Error(Nil)
        }
      })
      == [True]
  })
}
