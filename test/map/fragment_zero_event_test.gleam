//// Fragment Zero's run of the map's event rule (`genesis_prime/map/public_event`): inputs
//// and a time in, what each player is told and how the doors stand out. The event is the
//// client's PublicEvent 680 (World 3180) as its rows give it. Expected values come from
//// these places.
////
//// - Its rows' types, counts and WorldLocation2 rows, from the client's
////   PublicEventObjective table. 4397 (type 9) and 4421 (type 5) are a script's and a
////   find's, done by one participant (`0x1405f7a10`: the client reads no needed count for
////   them); 4422 (type 6, count 0) needs every participant.
//// - 4641 and 4642 (type 17) are talks with the units of TargetGroups 12471 (Creature2
////   68886) and 12458 (Creature2 68854) (`0x1405f5860`).
//// - The order of the steps, the places of 4421, 4420 and 4447 and which airlock door opens
////   after which goal are this project's guesses, from the goals' texts and the arrival
////   rows, each of which lies between its airlock's two doors. The six props are those of
////   the client's map files.

import genesis_prime/data/message/public_event_objective_status.{
  Active, Succeeded,
}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{
  type Input, type State, Dead, Loaded, Moved, Removed, UsedUnit,
} as events
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/creature/static_object.{DoorClosed, DoorOpen}
import genesis_prime/shared/public_event/news.{type News}
import genesis_prime/shared/unit/player_faction.{Exile}
import gleam/dict
import gleam/list
import gleam/option.{Some}
import gleam/set
import map/map_support
import support/fixture_tables
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

/// The timer bonus, open from the start, which no test here reads.
const timer = 4690

/// WorldLocation2 48725, where a player arrives, outside every goal's circle.
const start = #(9856.2, -5838.1)

/// The airlock iris doors, Creature2 65769, each by the prop it claims: the outer and inner
/// door of the Incubation, Biomatics and Creche airlocks.
const incubation_outer = 16_071_773_869_041

const incubation_inner = 16_316_587_004_913

const biomatics_outer = 52_694_960_002_010

const biomatics_inner = 52_798_039_217_114

const creche_outer = 46_372_768_142_324

const creche_inner = 46_269_688_927_220

fn creature(creature_id: Int) -> target_group.Unit {
  news_of.creature(creature_id, 248)
}

/// The talkers, of faction 466.
fn talker(creature_id: Int) -> target_group.Unit {
  news_of.creature(creature_id, 466)
}

/// The eight ambushers, four of each Creature2.
fn ambush() -> List(target_group.Unit) {
  list.append(
    list.repeat(creature(67_999), 4),
    list.repeat(creature(68_000), 4),
  )
}

/// The ambushers and the three lab bosses dead.
fn lab_dead() -> List(target_group.Unit) {
  list.append(ambush(), [
    creature(67_526),
    creature(67_527),
    creature(67_528),
  ])
}

/// The event of World 3180 with its stored creatures, nobody in it.
fn fragment_zero() -> State {
  events.new(
    tables: fixture_tables.shared(),
    events: public_event.of_world(
      tables: fixture_tables.shared(),
      world_id: 3180,
    ),
    records: [],
    stored: news_of.stored(
      list.flatten([
        lab_dead(),
        [
          creature(69_088),
          creature(67_522),
          creature(67_966),
          creature(67_931),
          talker(67_961),
          talker(68_886),
          talker(68_854),
        ],
      ]),
    ),
    found: set.new(),
  )
}

fn loaded(number: Int, at: #(Float, Float)) -> Input {
  Loaded(
    player: map_support.address(number),
    place: place_support.in_fragment_zero(x: at.0, z: at.1),
    faction: Exile,
    who: news_of.who(number),
  )
}

fn moved(number: Int, at: #(Float, Float)) -> Input {
  Moved(
    player: map_support.address(number),
    place: place_support.in_fragment_zero(x: at.0, z: at.1),
  )
}

fn left(number: Int) -> Input {
  Removed(player: map_support.address(number), why: events.Camped)
}

fn used(spawn: Int, unit: target_group.Unit) -> Input {
  UsedUnit(spawn: SpawnId(spawn), unit:, index: 0)
}

/// What finishes each step, in order, for player 1.
fn steps() -> List(List(Input)) {
  [
    // 4397, at WorldLocation2 48709.
    [moved(1, #(9870.3, -5920.8))],
    // 4422, at 49225.
    [moved(1, #(9894.7, -6032.5))],
    // 4425, the ambush.
    [Dead(ambush())],
    // 4426, at 48711.
    [moved(1, #(9685.7, -6098.1))],
    // 4421, at 48716.
    [moved(1, #(9400.1, -6081.3))],
    // 4423, 4449 and 4450, the three bosses, and 4424, the use of Jo.
    [Dead(lab_dead()), used(1, creature(67_966))],
    // 4427, at 48717.
    [moved(1, #(9685.9, -6098.4))],
    // 4429, at 48712.
    [moved(1, #(10_121.3, -6117.8))],
    // 4420, at 48726.
    [moved(1, #(10_474.8, -6171.1))],
    // 4417 and 4432.
    [
      Dead(list.append(lab_dead(), [creature(69_088)])),
      used(2, creature(67_931)),
    ],
    // 4418, at 48657.
    [moved(1, #(10_117.3, -6117.8))],
    // 4430, at 48713.
    [moved(1, #(9831.4, -6313.7))],
    // 4443, at 48680.
    [moved(1, #(9627.4, -6447.3))],
    // 4444.
    [Dead(list.append(lab_dead(), [creature(69_088), creature(67_522)]))],
    // 4445.
    [used(3, talker(67_961))],
    // 4446, at 48682.
    [moved(1, #(9830.7, -6316.0))],
    // 4641, the talk with Hugo.
    [used(4, talker(68_886))],
    // 4447, at 48683.
    [moved(1, #(9863.7, -5835.8))],
    // 4642, the talk with Hugo again.
    [used(5, talker(68_854))],
  ]
}

/// The state after the inputs, and what the last one told.
fn run(
  state: State,
  inputs: List(Input),
) -> #(State, List(#(UnitAddress, News))) {
  news_of.run(state, list.map(inputs, fn(input) { #(1000, input) }))
}

/// The run of the players who load at the start, after the first `count` steps.
fn after(count: Int, players: List(Int)) -> State {
  run(
    fragment_zero(),
    list.append(
      list.map(players, loaded(_, start)),
      list.flatten(list.take(steps(), count)),
    ),
  ).0
}

/// The goal `id` as the player `number` is told it.
fn told_of(
  news: List(#(UnitAddress, News)),
  number: Int,
  id: Int,
) -> List(news_of.Told) {
  news_of.goals_told(news, number:, without: timer)
  |> list.filter(fn(one) { one.id == id })
}

pub fn a_talk_counts_once_for_its_goal_while_the_goal_is_open_test() -> Nil {
  use <- owned_test.run(30_000)
  let talk = used(4, talker(68_886))
  let done = news_of.Told(4641, Succeeded, 1, 1, 1, 0)
  // Each row: the inputs before the one read, the input, and what player 1 is told of 4641.
  [
    #("a talk", [], talk, [done]),
    #("the same talk again", [talk], talk, []),
    #("a use of a unit of no goal", [], used(99, news_of.bystander()), []),
  ]
  |> list.each(fn(row) {
    let #(why, before, last, expected) = row
    let state = run(after(16, [1]), before).0
    let #(_, news) = run(state, [last])
    assert #(why, told_of(news, 1, 4641)) == #(why, expected)
  })

  // A talk before its goal opened is not kept for it.
  let state = run(after(15, [1]), [talk]).0
  let #(_, news) =
    run(state, list.flatten(list.take(list.drop(steps(), 15), 1)))
  assert told_of(news, 1, 4641) == [news_of.Told(4641, Active, 0, 0, 1, 0)]

  // Two players talk at once: each is told once. The second joins here, since `steps` moves
  // one player and several of the steps before need every one.
  let both = run(after(16, [1]), [loaded(2, start)]).0
  let #(state, first) = run(both, [talk])
  let #(_, second) = run(state, [talk])
  assert told_of(first, 1, 4641) == [done]
  assert told_of(first, 2, 4641) == [done]
  assert second == []
}

pub fn a_goal_is_done_by_as_many_of_its_players_as_its_type_asks_test() -> Nil {
  use <- owned_test.run(30_000)
  let at_the_ambush = #(9894.7, -6032.5)

  // 4397 opens with nobody inside its circle and stays open, needing one.
  let #(state, joined) =
    run(fragment_zero(), [loaded(2, start), loaded(1, start)])
  assert told_of(joined, 1, 4397) == [news_of.Told(4397, Active, 0, 0, 1, 1)]

  // One of the two players does it.
  let #(_, news) = run(state, [moved(1, #(9870.3, -5920.8))])
  assert told_of(news, 1, 4397) == [news_of.Told(4397, Succeeded, 1, 1, 1, 1)]
  assert told_of(news, 1, 4422) == [news_of.Told(4422, Active, 0, 0, 2, 2)]

  // A volume of count 0 needs every participant, one that lies dead outside its circle
  // too: the rule takes no death.
  let #(one_in, news) = run(after(1, [1, 2]), [moved(1, at_the_ambush)])
  assert told_of(news, 1, 4422) == [news_of.Told(4422, Active, 1, 1, 2, 2)]
  let #(_, news) = run(one_in, [moved(2, at_the_ambush)])
  assert told_of(news, 1, 4422) == [news_of.Told(4422, Succeeded, 2, 2, 2, 2)]

  // A player who joins mid-run is needed too.
  let #(_, news) = run(one_in, [loaded(3, start)])
  assert told_of(news, 1, 4422) == [news_of.Told(4422, Active, 1, 1, 3, 3)]

  // The last player outside leaves, which completes the goal.
  let #(_, news) = run(one_in, [left(2)])
  assert told_of(news, 1, 4422) == [news_of.Told(4422, Succeeded, 1, 1, 1, 1)]

  // With nobody left in the map the goal stays open.
  let #(_, news) = run(one_in, [left(1), left(2), loaded(1, start)])
  assert told_of(news, 1, 4422) == [news_of.Told(4422, Active, 0, 0, 1, 1)]

  // The record's place wins over the row's: 4421's row names WorldLocation2 48521, its
  // record 48716.
  let #(state, news) = run(after(4, [1]), [moved(1, #(9713.5, -6096.3))])
  assert told_of(news, 1, 4421) == []
  let #(_, news) = run(state, [moved(1, #(9400.1, -6081.3))])
  assert told_of(news, 1, 4421) == [news_of.Told(4421, Succeeded, 1, 1, 1, 1)]
}

pub fn each_airlock_door_opens_with_the_goal_its_prop_names_test() -> Nil {
  use <- owned_test.run(30_000)
  let all = [
    incubation_outer,
    incubation_inner,
    biomatics_outer,
    biomatics_inner,
    creche_outer,
    creche_inner,
  ]
  // Each row: how many steps are done, and how many of the doors, in their order, stand
  // open.
  [#(0, 0), #(2, 0), #(3, 1), #(4, 2), #(6, 2), #(7, 3), #(8, 4), #(10, 4)]
  |> list.append([#(11, 5), #(12, 6), #(19, 6)])
  |> list.each(fn(row) {
    let #(count, open) = row
    let expected =
      list.index_map(all, fn(prop, index) {
        #(#(Creature2Id(65_769), Some(prop)), case index < open {
          True -> DoorOpen
          False -> DoorClosed
        })
      })
      |> dict.from_list
    assert #(count, events.doors(after(count, [1]))) == #(count, expected)
  })
}
