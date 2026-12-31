//// The weighted kill goals of the expedition Outpost M-13 (the client's PublicEvent 108,
//// World 1319) run by the map's event rule (`genesis_prime/map/public_event`), on units of the
//// tests' own. Expected values come from these places.
////
//// - PublicEventObjective 254 (type 8, count 1, Creature2 23455 "Ransacker" Rorgh) and 256
////   (type 5, count 30, the creatures of the hive).
//// - What one death of a hive creature counts for is bezgelor's tester's: an Infector
////   (Creature2 23536, 69080) 5, a Hive Pod (23514, 69079) 3 and an Infected Miner (23500,
////   69077) 1.

import genesis_prime/data/message/public_event_objective_status.{
  Active, Succeeded,
}
import genesis_prime/data/table/id.{Creature2Id, PublicEventObjectiveId}
import genesis_prime/data/world/dungeon_event.{
  type Goal, type Weighed, Named, Weighed,
}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{type Input, type State, Dead} as events
import gleam/list
import support/dungeon_walk_support as walk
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
  walk.over_units(world_id: 1319, event_id: 108, steps:, stored:)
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
