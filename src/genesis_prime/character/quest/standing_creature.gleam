//// The creatures that stand because a quest goal needs them, as the content load checks them.
//// A stored row of a creature Friendly to both player factions that gives no quest and has no
//// service is left out of the world (`spawn.left_out_for`); a creature of these rows is not.
////
//// ```
//// content.load: rows ─▶ select(rows, tables) ─▶ Set(creature) | refusals
////                         └─▶ spawn.plan_routed(standing_creatures:)
//// ```
////
//// What happens at each failure point:
////
//// | Point | What happens |
//// |---|---|
//// | the creature has no Creature2 row | the load stops, naming the row |
//// | the goal has no QuestObjective row, or no Quest2 lists it | the load stops, naming the row |
//// | the goal does not name the creature | the load stops, naming the row |

import genesis_prime/data/world/touch_goal.{type TouchGoal}
import genesis_prime/character/quest/objective_row
import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, QuestObjectiveId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/target_group
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The table's name in a refusal and in the log.
pub const table = "standing_creature"

/// What the server leaves undone of the quests these creatures are for, each in plain words.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest creatures",
      missing: "The quest Caretaker Showdown cannot be finished: its people come by a script that the server does not run.",
    ),
    gap.Entry(
      area: "Quest creatures",
      missing: "34 creatures that a quest asks the player to talk to or to cast at do not stand, as the client has them friendly to both sides.",
    ),
    gap.Entry(
      area: "Quest creatures",
      missing: "The attackers of Celestion's quest to defend the Red Caretaker do not come.",
    ),
    gap.Entry(
      area: "Quest creatures",
      missing: "The Memory Core Fragments of Exo-Lab A37 stand at 12 of about 100 recorded places, and which way each faces is a guess.",
    ),
  ]
}

/// A row of the standing_creature table: a Creature2 id and the goal that names it.
pub type Row {
  Row(creature_id: Int, objective_id: Int)
}

/// The touch goals among the rows: a creature for each goal the player moves through it for.
pub fn touch_goals(
  rows _rows: List(Row),
  tables _tables: table_store.Tables,
) -> List(TouchGoal) {
  []
}

/// The creatures of the rows, or every row the load refuses.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(Set(Int), List(Refusal)) {
  let listed = case rows {
    [] -> dict.new()
    _ -> quest_log.listed_objectives(tables:)
  }
  let refusals =
    list.filter_map(rows, fn(row) {
      let creature_broken = case
        creature2.get(tables, Creature2Id(row.creature_id))
      {
        Ok(_) -> []
        Error(Nil) -> ["the client's Creature2 table has no such row"]
      }
      let goal_broken =
        objective_row.rules_broken(
          objective_id: row.objective_id,
          tables:,
          listed:,
          broken: naming(row.creature_id),
        )
      case list.append(creature_broken, goal_broken) {
        [] -> Error(Nil)
        broken ->
          Ok(Refusal(
            table:,
            row: RowId(row.creature_id),
            rule: string.join(broken, "; "),
          ))
      }
    })
  case refusals {
    [] -> Ok(set.from_list(list.map(rows, fn(row) { row.creature_id })))
    _ -> Error(refusals)
  }
}

/// The rule that the goal names the creature: a talk goal's own creature (type 3), or a cast
/// goal (type 11) whose reward pane lists it.
fn naming(creature_id: Int) -> objective_row.Broken {
  fn(tables, _quest, _index, objective: quest_row.Objective) {
    let casts =
      quest_objective.get(tables:, id: QuestObjectiveId(objective.objective_id))
      |> result.map(objective_kind.is_type_11)
      == Ok(True)
    let named =
      objective_kind.talked_creature(objective.kind)
      == Ok(Creature2Id(creature_id))
      || {
        casts
        && list.contains(
          target_group.listed_creatures(tables:, group: objective.reward_pane),
          creature_id,
        )
      }
    case named {
      True -> []
      False -> [
        "the goal "
        <> int.to_string(objective.objective_id)
        <> " does not name the creature",
      ]
    }
  }
}
