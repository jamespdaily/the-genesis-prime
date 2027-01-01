//// The creatures that stand because a quest goal needs them, as the content load checks them.
//// A stored row of a creature Friendly to both player factions that gives no quest and has no
//// service is left out of the world (`spawn.left_out_for`); a creature of these rows is not.
////
//// ```
//// content.load: rows ─▶ select(rows, tables) ─▶ Set(creature) | refusals
////                         └─▶ spawn.plan_routed(standing_creatures:)
////               rows ─▶ touch_goals(rows, tables) ─▶ the units and the quest rule
//// ```
////
//// What happens at each failure point:
////
//// | Point | What happens |
//// |---|---|
//// | the creature has no Creature2 row | the load stops, naming the row |
//// | the goal has no QuestObjective row, or no Quest2 lists it | the load stops, naming the row |
//// | the goal does not name the creature | the load stops, naming the row |

import genesis_prime/character/quest/objective_row
import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, QuestObjectiveId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/target_group
import genesis_prime/data/world/touch_goal.{type TouchGoal, TouchGoal}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/place_count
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
      missing: "The quest Caretaker Showdown cannot be finished: one of its goals is counted only by a script that the server does not run.",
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

/// The touch goals among the rows: each creature with the goal the player moves through it
/// for, at the quest and the slot that list the goal.
pub fn touch_goals(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> List(TouchGoal) {
  let listed = case rows {
    [] -> dict.new()
    _ -> quest_log.listed_objectives(tables:)
  }
  list.flat_map(rows, fn(row) {
    dict.get(listed, row.objective_id)
    |> result.unwrap([])
    |> list.filter_map(fn(place) {
      let #(quest, index, objective) = place
      let creature_id = Creature2Id(row.creature_id)
      case
        is_touched(
          tables:,
          creature_id:,
          quest_id: quest.id,
          index:,
          objective:,
        )
      {
        True ->
          Ok(TouchGoal(
            creature_id:,
            quest_id: quest.id,
            index:,
            objective_id: objective.objective_id,
          ))
        False -> Error(Nil)
      }
    })
  })
}

/// Whether a player meets the goal by moving through the creature: a virtual item goal with
/// no reward pane that no creature links, and a creature the client offers no use of that it
/// shows only while this quest's goal is open (its visibility prerequisite).
fn is_touched(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> Bool {
  objective_kind.is_virtual_item(objective.kind)
  && objective.reward_pane == 0
  && !objective_link.is_linked(tables:, quest_id:, index:)
  && case creature2.get(tables, creature_id) {
    Ok(row) ->
      place_count.never_offered(row:)
      && list.contains(objective_link.visibility_links(tables:, row:), #(
        quest_id,
        index,
      ))
    Error(Nil) -> False
  }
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

/// The rule that the goal names the creature: a talk goal's own creature (type 3), one the
/// TargetGroup lists that is a talk checklist's (type 18, `QuestObjective.type.18`) or the
/// reward pane of a cast goal (type 11), or a goal met by moving through it (`is_touched`).
fn naming(creature_id: Int) -> objective_row.Broken {
  fn(tables, quest: quest_row.Quest, index, objective: quest_row.Objective) {
    let casts =
      quest_objective.get(tables:, id: QuestObjectiveId(objective.objective_id))
      |> result.map(objective_kind.is_type_11)
      == Ok(True)
    let group = case
      objective_kind.talked_checklist_group(objective.kind),
      casts
    {
      Ok(checklist), _ -> Ok(checklist.value)
      Error(Nil), True -> Ok(objective.reward_pane)
      Error(Nil), False -> Error(Nil)
    }
    let named =
      objective_kind.talked_creature(objective.kind)
      == Ok(Creature2Id(creature_id))
      || result.map(group, fn(group) {
        list.contains(
          target_group.listed_creatures(tables:, group:),
          creature_id,
        )
      })
      == Ok(True)
      || is_touched(
        tables:,
        creature_id: Creature2Id(creature_id),
        quest_id: quest.id,
        index:,
        objective:,
      )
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
