//// Fragment Zero's run of the map's event rule (`genesis_prime/map/public_event`): inputs
//// and a time in, what each player is told and how the doors stand out. The event is the
//// client's PublicEvent 680 (World 3180) as its rows give it. Expected values come from
//// these places.
////
//// - Its rows' types, counts and WorldLocation2 rows, from the client's
////   PublicEventObjective table. 4397 (type 9) and 4421 (type 5) are a script's and a
////   find's, done by one participant (`0x1405f7a10`: the client reads no needed count for
////   them); 4422 (type 6, count 0) needs every participant.
//// - The bonus goals' counts, types and TargetGroups are their rows'; when each opens is
////   bezgelor's (the Skeech hunt, the eggs, the recordings, the crates, the panels) and this
////   project's guess (the order of the Skeech tiers, the two single recordings).
//// - A goal of type 4 counts a mask of the used units' checklist indexes (`0x14007b2d0`).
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
import genesis_prime/map/public_event.{type Input, type State, Dead, UsedUnit} as events
import genesis_prime/platform/address/unit_address
import genesis_prime/shared/creature/static_object.{DoorClosed, DoorOpen}
import genesis_prime/shared/public_event/news.{type News}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import support/fixture_tables
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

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

/// The creatures of the two recordings.
const both_recordings = [67_967, 67_968]

/// The goals beside the steps.
const bonus_goals = [4416, 4584, 4585, 4586, 4448, 4454, 4455, 4632, 4431, 4635]

/// Deaths of this many Skeech of TargetGroup 12254, at least four, one of each creature.
fn skeech(count: Int) -> List(target_group.Unit) {
  list.append(list.repeat(creature(67_516), count - 3), [
    creature(67_518),
    creature(67_519),
    creature(67_520),
  ])
}

/// Deaths of this many Xenobite eggs, at least one of each size.
fn eggs(count: Int) -> List(target_group.Unit) {
  list.append(list.repeat(creature(68_811), count - 1), [creature(68_812)])
}

/// A cargo crate, a control panel and the two recordings, of faction 219.
fn thing(creature_id: Int) -> target_group.Unit {
  news_of.creature(creature_id, 219)
}

/// The event of World 3180 with its stored creatures, nobody in it.
fn fragment_zero() -> State {
  fragment_zero_storing(crates: 12, recordings: both_recordings)
}

/// The same with this many cargo crates and these recordings stored.
fn fragment_zero_storing(
  crates crates: Int,
  recordings recordings: List(Int),
) -> State {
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
        list.map(recordings, thing),
        skeech(200),
        eggs(32),
        list.repeat(thing(67_965), crates),
        list.repeat(thing(68_856), 3),
      ]),
    ),
    found: set.new(),
  )
}

fn loaded(number: Int, at: #(Float, Float)) -> Input {
  news_of.loaded(number, place_support.in_fragment_zero(x: at.0, z: at.1))
}

fn moved(number: Int, at: #(Float, Float)) -> Input {
  news_of.moved(number, place_support.in_fragment_zero(x: at.0, z: at.1))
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

/// The run of the players who load at the start, after the first `count` steps.
fn after(count: Int, players: List(Int)) -> State {
  news_of.run_at_once(
    fragment_zero(),
    list.append(
      list.map(players, loaded(_, start)),
      list.flatten(list.take(steps(), count)),
    ),
  ).0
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
    let state = news_of.run_at_once(after(16, [1]), before).0
    let #(_, news) = news_of.run_at_once(state, [last])
    assert #(why, news_of.told_of(news, 1, 4641)) == #(why, expected)
  })

  // A talk before its goal opened is not kept for it.
  let state = news_of.run_at_once(after(15, [1]), [talk]).0
  let #(_, news) =
    news_of.run_at_once(
      state,
      list.flatten(list.take(list.drop(steps(), 15), 1)),
    )
  assert news_of.told_of(news, 1, 4641)
    == [news_of.Told(4641, Active, 0, 0, 1, 0)]

  // Two players talk at once: each is told once. The second joins here, since `steps` moves
  // one player and several of the steps before need every one.
  let both = news_of.run_at_once(after(16, [1]), [loaded(2, start)]).0
  let #(state, first) = news_of.run_at_once(both, [talk])
  let #(_, second) = news_of.run_at_once(state, [talk])
  assert news_of.told_of(first, 1, 4641) == [done]
  assert news_of.told_of(first, 2, 4641) == [done]
  assert second == []
}

pub fn a_goal_is_done_by_as_many_of_its_players_as_its_type_asks_test() -> Nil {
  use <- owned_test.run(30_000)
  let at_the_ambush = #(9894.7, -6032.5)

  // 4397 opens with nobody inside its circle and stays open, needing one.
  let #(state, joined) =
    news_of.run_at_once(fragment_zero(), [loaded(2, start), loaded(1, start)])
  assert news_of.told_of(joined, 1, 4397)
    == [news_of.Told(4397, Active, 0, 0, 1, 1)]

  // One of the two players does it.
  let #(_, news) = news_of.run_at_once(state, [moved(1, #(9870.3, -5920.8))])
  assert news_of.told_of(news, 1, 4397)
    == [news_of.Told(4397, Succeeded, 1, 1, 1, 1)]
  assert news_of.told_of(news, 1, 4422)
    == [news_of.Told(4422, Active, 0, 0, 2, 2)]

  // A volume of count 0 needs every participant, one that lies dead outside its circle
  // too: the rule takes no death.
  let #(one_in, news) =
    news_of.run_at_once(after(1, [1, 2]), [moved(1, at_the_ambush)])
  assert news_of.told_of(news, 1, 4422)
    == [news_of.Told(4422, Active, 1, 1, 2, 2)]
  let #(_, news) = news_of.run_at_once(one_in, [moved(2, at_the_ambush)])
  assert news_of.told_of(news, 1, 4422)
    == [news_of.Told(4422, Succeeded, 2, 2, 2, 2)]

  // A player who joins mid-run is needed too.
  let #(_, news) = news_of.run_at_once(one_in, [loaded(3, start)])
  assert news_of.told_of(news, 1, 4422)
    == [news_of.Told(4422, Active, 1, 1, 3, 3)]

  // The last player outside leaves, which completes the goal.
  let #(_, news) = news_of.run_at_once(one_in, [news_of.camped(2)])
  assert news_of.told_of(news, 1, 4422)
    == [news_of.Told(4422, Succeeded, 1, 1, 1, 1)]

  // With nobody left in the map the goal stays open.
  let #(_, news) =
    news_of.run_at_once(one_in, [
      news_of.camped(1),
      news_of.camped(2),
      loaded(1, start),
    ])
  assert news_of.told_of(news, 1, 4422)
    == [news_of.Told(4422, Active, 0, 0, 1, 1)]

  // The record's place wins over the row's: 4421's row names WorldLocation2 48521, its
  // record 48716.
  let #(state, news) =
    news_of.run_at_once(after(4, [1]), [moved(1, #(9713.5, -6096.3))])
  assert news_of.told_of(news, 1, 4421) == []
  let #(_, news) = news_of.run_at_once(state, [moved(1, #(9400.1, -6081.3))])
  assert news_of.told_of(news, 1, 4421)
    == [news_of.Told(4421, Succeeded, 1, 1, 1, 1)]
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

/// The bonus goals a player is told of, by a join or by a change.
fn bonus_told(
  news: List(#(unit_address.UnitAddress, News)),
  number: Int,
) -> List(news_of.Told) {
  news_of.goals_told(news, number:, without: 0)
  |> list.filter(fn(one) { list.contains(bonus_goals, one.id) })
}

/// The goals a player that joins the run now is told are open, among the bonus goals.
fn open_to_a_late_player(state: State) -> List(Int) {
  let #(_, news) = news_of.run_at_once(state, [loaded(2, start)])
  bonus_told(news, 2)
  |> list.filter(fn(one) { one.status == Active })
  |> list.map(fn(one) { one.id })
}

fn crate(spawn: Int) -> Input {
  used(spawn, thing(67_965))
}

fn panel(spawn: Int, index: Int) -> Input {
  UsedUnit(spawn: SpawnId(spawn), unit: thing(68_856), index:)
}

/// The run after the first `count` steps and then the inputs, one player in it.
fn then(count: Int, inputs: List(Input)) -> State {
  news_of.run_at_once(after(count, [1]), inputs).0
}

pub fn a_bonus_goal_opens_at_its_opening_and_delays_no_step_test() -> Nil {
  use <- owned_test.run(60_000)
  let at_first = [4416]
  let with_jo_found = [4416, 4448, 4454, 4455, 4632]
  let with_4429_open = [4416, 4448, 4454, 4455, 4632, 4431]
  let with_4420_open = [4416, 4448, 4454, 4455, 4632, 4431, 4635]
  // Each row: how many steps are done, and the bonus goals open then. No bonus goal is
  // finished, and every step goes on.
  [
    #(0, at_first),
    #(4, at_first),
    #(5, with_jo_found),
    #(6, with_jo_found),
    #(7, with_4429_open),
    #(8, with_4420_open),
    #(18, with_4420_open),
  ]
  |> list.each(fn(row) {
    let #(count, open) = row
    assert #(count, open_to_a_late_player(after(count, [1])))
      == #(count, list.sort(open, int.compare))
  })
  let #(_, news) = news_of.run_at_once(after(18, [1]), [loaded(2, start)])
  assert news_of.told_of(news, 2, 4642)
    == [news_of.Told(4642, Active, 0, 0, 1, 0)]
}

pub fn the_skeech_hunt_goes_on_to_its_next_tier_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, news) = news_of.run_at_once(after(0, [1]), [Dead(skeech(19))])
  assert bonus_told(news, 1) == [news_of.Told(4416, Active, 19, 19, 20, 0)]

  // The 20th death finishes 4416 and opens 4584 with the 20 counted, in one step.
  let #(_, news) = news_of.run_at_once(state, [Dead(skeech(20))])
  assert bonus_told(news, 1)
    == [
      news_of.Told(4416, Succeeded, 20, 20, 20, 0),
      news_of.Told(4584, Active, 20, 20, 50, 0),
    ]

  let #(_, news) = news_of.run_at_once(after(0, [1]), [Dead(skeech(200))])
  assert bonus_told(news, 1)
    == [
      news_of.Told(4416, Succeeded, 20, 20, 20, 0),
      news_of.Told(4584, Succeeded, 50, 50, 50, 0),
      news_of.Told(4585, Succeeded, 100, 100, 100, 0),
      news_of.Told(4586, Succeeded, 200, 200, 200, 0),
    ]
}

pub fn a_death_before_a_bonus_goal_opens_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, news) = news_of.run_at_once(after(4, [1]), [Dead(eggs(5))])
  assert news_of.told_of(news, 1, 4632) == []
  // Jo is found, which opens the eggs' goal.
  let #(_, news) = news_of.run_at_once(state, [moved(1, #(9400.1, -6081.3))])
  assert news_of.told_of(news, 1, 4632)
    == [news_of.Told(4632, Active, 5, 5, 30, 0)]
}

pub fn ten_crates_finish_the_crate_goal_and_each_counts_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let told = fn(news) { news_of.told_of(news, 1, 4431) }
  // Before 4431 opens a crate counts nothing, and it is not kept for later.
  let #(state, news) = news_of.run_at_once(after(6, [1]), [crate(101)])
  assert told(news) == []
  let assert [opening, ..] = list.drop(steps(), 6)
  let #(state, news) = news_of.run_at_once(state, opening)
  assert told(news) == [news_of.Told(4431, Active, 0, 0, 10, 0)]

  let #(state, news) = news_of.run_at_once(state, [crate(101)])
  assert told(news) == [news_of.Told(4431, Active, 1, 1, 10, 0)]
  let #(state, news) = news_of.run_at_once(state, [crate(101)])
  assert told(news) == []

  let state =
    news_of.run_at_once(state, list.map([102, 103, 104, 105], crate)).0
  let state =
    news_of.run_at_once(state, list.map([106, 107, 108, 109], crate)).0
  let #(state, news) = news_of.run_at_once(state, [crate(110)])
  assert told(news) == [news_of.Told(4431, Succeeded, 10, 10, 10, 0)]
  let #(_, news) = news_of.run_at_once(state, [crate(111)])
  assert told(news) == []
}

pub fn the_two_recordings_finish_their_own_goals_and_the_shared_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = used(201, thing(67_967))
  let second = used(202, thing(67_968))
  let #(state, news) = news_of.run_at_once(after(5, [1]), [first])
  assert bonus_told(news, 1)
    == [
      news_of.Told(4448, Active, 1, 1, 2, 0),
      news_of.Told(4454, Succeeded, 1, 1, 1, 0),
    ]
  let #(state, news) = news_of.run_at_once(state, [first])
  assert bonus_told(news, 1) == []
  let #(_, news) = news_of.run_at_once(state, [second])
  assert bonus_told(news, 1)
    == [
      news_of.Told(4448, Succeeded, 2, 2, 2, 0),
      news_of.Told(4455, Succeeded, 1, 1, 1, 0),
    ]
}

pub fn each_panel_sets_its_bit_and_three_finish_the_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let told = fn(news) { news_of.told_of(news, 1, 4635) }
  let #(state, news) = news_of.run_at_once(after(8, [1]), [panel(301, 0)])
  assert told(news) == [news_of.Told(4635, Active, 1, 1, 3, 0)]
  let #(state, news) = news_of.run_at_once(state, [panel(302, 1)])
  assert told(news) == [news_of.Told(4635, Active, 3, 2, 3, 0)]
  let #(_, news) = news_of.run_at_once(state, [panel(303, 2)])
  assert told(news) == [news_of.Told(4635, Succeeded, 7, 3, 3, 0)]
}

pub fn thirty_egg_deaths_finish_the_egg_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let told = fn(news) { news_of.told_of(news, 1, 4632) }
  let #(state, news) = news_of.run_at_once(after(5, [1]), [Dead(eggs(29))])
  assert told(news) == [news_of.Told(4632, Active, 29, 29, 30, 0)]
  let #(state, news) = news_of.run_at_once(state, [Dead(eggs(30))])
  assert told(news) == [news_of.Told(4632, Succeeded, 30, 30, 30, 0)]
  let #(_, news) = news_of.run_at_once(state, [Dead(eggs(31))])
  assert told(news) == []
}

pub fn the_event_succeeds_with_every_bonus_goal_open_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert [last] = list.drop(steps(), 18)
  let #(state, told) = news_of.run_at_once(after(18, [1]), last)
  let assert [end] =
    list.filter_map(told, fn(one) {
      case one.1 {
        news.Ended(end:) -> Ok(end)
        _ -> Error(Nil)
      }
    })
    as "the player is told the event ended"
  assert end.won
  list.each([4416, 4448, 4454, 4455, 4632, 4431, 4635], fn(id) {
    assert list.contains(
      list.map(end.objectives, fn(one) { #({ one.0 }.value, one.1) }),
      #(id, Active),
    )
      as int.to_string(id)
  })

  // A player that enters the finished copy is told of the steps as done, and of no bonus
  // goal.
  let #(_, told) = news_of.run_at_once(state, [loaded(2, start)])
  let assert [done] =
    list.filter_map(told, fn(one) {
      case one.1 {
        news.Left(done:, ..) -> Ok(list.map(done, fn(id) { id.value }))
        _ -> Error(Nil)
      }
    })
  assert list.contains(done, 4642)
  assert list.filter(done, list.contains(bonus_goals, _)) == []
}

pub fn a_bonus_goal_with_too_few_units_stays_closed_test() -> Nil {
  use <- owned_test.run(60_000)
  // Nine crates are stored where the goal needs ten.
  let inputs = list.flatten(list.take(steps(), 8))
  let state =
    news_of.run_at_once(
      fragment_zero_storing(crates: 9, recordings: both_recordings),
      [loaded(1, start), ..inputs],
    ).0
  assert open_to_a_late_player(state) == [4416, 4448, 4454, 4455, 4632, 4635]
  let #(state, news) = news_of.run_at_once(state, [crate(101)])
  assert news == []
  let rest = list.flatten(list.drop(steps(), 8))
  let #(_, news) = news_of.run_at_once(state, rest)
  assert list.any(news, fn(one) {
    case one.1 {
      news.Ended(end:) -> end.won
      _ -> False
    }
  })
}

pub fn a_recordings_own_goal_opens_when_the_other_recording_is_not_stored_test() -> Nil {
  use <- owned_test.run(60_000)
  let inputs = list.flatten(list.take(steps(), 8))
  let state =
    news_of.run_at_once(
      fragment_zero_storing(crates: 10, recordings: [67_968]),
      [loaded(1, start), ..inputs],
    ).0
  assert open_to_a_late_player(state) == [4416, 4431, 4455, 4632, 4635]
    as "the goal of both recordings and that of the missing one stay closed"
}

pub fn a_late_players_snapshot_holds_the_bonus_goals_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    then(8, [
      Dead(list.append(lab_dead(), skeech(25))),
      crate(101),
      panel(303, 2),
    ])
  let #(_, news) = news_of.run_at_once(state, [loaded(2, start)])
  assert bonus_told(news, 2)
    == [
      news_of.Told(4416, Succeeded, 20, 20, 20, 0),
      news_of.Told(4431, Active, 1, 1, 10, 0),
      news_of.Told(4448, Active, 0, 0, 2, 0),
      news_of.Told(4454, Active, 0, 0, 1, 0),
      news_of.Told(4455, Active, 0, 0, 1, 0),
      news_of.Told(4584, Active, 25, 25, 50, 0),
      news_of.Told(4632, Active, 0, 0, 30, 0),
      news_of.Told(4635, Active, 4, 1, 3, 0),
    ]
}
