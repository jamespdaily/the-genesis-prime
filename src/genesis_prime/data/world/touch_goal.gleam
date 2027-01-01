//// A quest goal a player meets by moving through a creature. The pairs are the rows of the
//// standing_creature table whose creature the client ties to the goal by its visibility
//// prerequisite (genesis_prime/character/quest/standing_creature `touch_goals`). The unit
//// asks them at each move (genesis_prime/unit/movement/touch) and the quest rule counts a
//// touch by them (genesis_prime/character/quest/objective).

import genesis_prime/data/table/id.{type Creature2Id}
import gleam/list
import gleam/set.{type Set}

/// One creature of a touch goal, with the goal's quest, its index among the quest's
/// objectives and its QuestObjective id.
pub type TouchGoal {
  TouchGoal(
    creature_id: Creature2Id,
    quest_id: Int,
    index: Int,
    objective_id: Int,
  )
}

/// The QuestObjective ids of the touch goals.
pub fn objectives(goals goals: List(TouchGoal)) -> Set(Int) {
  set.from_list(list.map(goals, fn(goal) { goal.objective_id }))
}

/// The creatures a player moves through for the goal of this QuestObjective id.
pub fn creatures_of(
  goals goals: List(TouchGoal),
  objective_id objective_id: Int,
) -> List(Creature2Id) {
  list.filter_map(goals, fn(goal) {
    case goal.objective_id == objective_id {
      True -> Ok(goal.creature_id)
      False -> Error(Nil)
    }
  })
}
