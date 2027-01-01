//// The quest goals a player meets by moving through a creature (an energy shard): the
//// client offers no use of it, so the server sees the move pass it.
////
//// ```
//// the client's move ─▶ crossed ─▶ a Touched for each shown creature of an open touch goal
////                                 that the move passes into ─▶ the character counts it
//// ```
////
//// The goal is asked first: the shown units are read only for a player who has one open.
//// A move is passed as a throw's cap is (genesis_prime/unit/movement/pad): from outside the
//// space to any point inside it, wherever the move ends.

import genesis_prime/data/gap
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/touch_goal.{type TouchGoal}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_view
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/pad
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/result

/// The space of a creature a player moves through: a sphere of radius 4 about the point 2
/// above it. A marked guess: no client row names a size, and the player passes it at the
/// height of their feet.
const reach = pad.Sphere(radius: 4.0, height: 2.0)

/// What the move from `from` to `to` touched. A move that leaves a platform touches nothing:
/// the place held while aboard is where the player boarded, not where the ride took them.
pub fn crossed(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  goals goals: List(TouchGoal),
  from from: movement.State,
  to to: movement.State,
  now_ms now_ms: Int,
) -> List(objective_event.Event) {
  use <- bool.guard(movement.aboard(state: from) != None, [])
  let from = movement.place(state: from)
  let to = movement.place(state: to)
  use <- bool.guard(from == to || !pad.may_step(entered:), [])
  let view = entered.copies.quests.view
  let open =
    list.filter_map(goals, fn(goal) {
      use <- bool.guard(
        !quest_view.is_active(view:, quest_id: goal.quest_id),
        Error(Nil),
      )
      let quest = quest_view.quest_of(tables:, quest_id: goal.quest_id)
      case quest_view.objective_open(view:, quest:, index: goal.index) {
        True -> Ok(goal.creature_id)
        False -> Error(Nil)
      }
    })
  use <- bool.guard(list.is_empty(open), [])
  list.filter_map(dict.to_list(entered.shown), fn(entry) {
    let #(unit_id, one) = entry
    use creature_id <- result.try(shown.creature_of(one))
    use <- bool.guard(!list.contains(open, creature_id), Error(Nil))
    use spawn_id <- result.try(shown.spawn_of(one))
    use #(unit, _) <- result.try(shown.target_of(tables:, shown: one))
    use at <- result.try(shown.place_of(
      picture: entered.shown,
      unit_id:,
      now_ms:,
    ))
    use <- bool.guard(
      !pad.stepped_onto(pad: at, reach:, from:, to:),
      Error(Nil),
    )
    Ok(objective_event.Touched(
      target: unit,
      unit: objective_event.SpawnedUnit(unit_id:, spawn_id:),
    ))
  })
}

/// What the server does not know of the goals a player moves through, for the coverage
/// measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest objectives",
      missing: "How near a player must pass an energy shard of the quest Tresayne's Late Arrival is a guess, a sphere of radius 4 whose centre is 2 above the shard: no client row names a size.",
    ),
    gap.Entry(
      area: "Quest objectives",
      missing: "The crystals of quests 5887 and 5888, which a player meets by moving through them, do not count, so both quests stay open.",
    ),
  ]
}
