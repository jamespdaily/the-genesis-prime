//// The squad goals of the expedition The Gauntlet (the client's PublicEvent 446, World 2183)
//// run by the map's event rule (`genesis_prime/map/public_event`), on units of the tests' own.
//// Expected values come from these places.
////
//// - PublicEventObjective 1869 and 1871 are of type 14 (KillClusterTargetGroup) with count 1,
////   and TargetGroup 6863 lists the three of the Goon Squad (Creature2 48588, 48589 and
////   48591) and 6865 the two of Slice and Dice (48557 and 48558). 1874 is of type 0 with
////   count 1, and TargetGroup 6867 lists Shock King (48554).

import genesis_prime/data/message/public_event_objective_status.{
  Active, Succeeded,
}
import genesis_prime/data/table/id.{PublicEventObjectiveId}
import genesis_prime/data/world/dungeon_event.{Counted, Used}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{type Input, type State, Dead} as events
import gleam/list
import support/dungeon_walk_support as walk
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

const pilot = 48_580

const goon_squad = [48_588, 48_589, 48_591]

const slice_and_dice = [48_557, 48_558]

const shock_king = 48_554

fn units(creature_ids: List(Int)) -> List(target_group.Unit) {
  list.map(creature_ids, news_of.creature(_, 218))
}

fn loaded(number: Int) -> Input {
  news_of.loaded(number, at(537.47, -506.15))
}

fn at(x: Float, z: Float) {
  place_support.at(world_id: 2183, world_zone_id: 1, x:, y: 0.0, z:)
}

/// Event 446 with a talk with the pilot and then the goal, over the pilot and these units,
/// after the pilot's player has loaded.
fn before_the_goal(goal: Int, stored: List(Int)) -> State {
  let state =
    walk.over_units(
      world_id: 2183,
      event_id: 446,
      steps: [
        [Used(PublicEventObjectiveId(1821))],
        [Counted(PublicEventObjectiveId(goal))],
      ],
      stored: units([pilot, ..stored]),
    )
  news_of.run_at_once(state, [loaded(1)]).0
}

pub fn a_squad_goal_is_done_when_its_whole_squad_is_dead_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row: the goal, the stored units, the dead before the goal opens, those after it,
  // and the status and count player 1 is told of last.
  [
    #("1 of the 3 Goons", 1869, goon_squad, [], [48_588], #(Active, 0)),
    #("2 of the 3", 1869, goon_squad, [], [48_588, 48_589], #(Active, 0)),
    #("all 3", 1869, goon_squad, [], goon_squad, #(Succeeded, 1)),
    #("1 of Slice and Dice", 1871, slice_and_dice, [], [48_557], #(Active, 0)),
    #("both", 1871, slice_and_dice, [], slice_and_dice, #(Succeeded, 1)),
    #(
      "a death before the goal opens",
      1869,
      goon_squad,
      [48_588],
      [48_589, 48_591],
      #(Succeeded, 1),
    ),
    #(
      "a death before the goal opens, one still alive",
      1869,
      goon_squad,
      [48_588],
      [48_589],
      #(Active, 0),
    ),
    #(
      "one death of a type 0 goal with two stored",
      1874,
      [shock_king, shock_king],
      [],
      [shock_king],
      #(Succeeded, 1),
    ),
  ]
  |> list.each(fn(row) {
    let #(why, goal, stored, before, after, expected) = row
    let state = before_the_goal(goal, stored)
    let #(state, _) = news_of.run_at_once(state, [Dead(units(before))])
    let #(state, opened) =
      news_of.run_at_once(state, walk.uses(units([pilot]), from: 1))
    let #(_, counted) =
      news_of.run_at_once(state, [Dead(units(list.append(before, after)))])
    let assert Ok(told) = walk.stands(list.append(opened, counted), goal) as why
    assert #(why, told) == #(why, expected)
  })
}

pub fn a_squad_goal_with_no_squad_does_not_run_test() -> Nil {
  use <- owned_test.run(60_000)
  [
    #("the Goon Squad is stored", goon_squad, False),
    #("nobody of the Goon Squad is stored", [], True),
  ]
  |> list.each(fn(row) {
    let #(why, stored, empty) = row
    let state =
      walk.over_units(
        world_id: 2183,
        event_id: 446,
        steps: [[Counted(PublicEventObjectiveId(1869))]],
        stored: units([pilot, ..stored]),
      )
    assert #(why, events.is_empty(state)) == #(why, empty)
  })
}
