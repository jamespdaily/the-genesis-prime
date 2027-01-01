//// The creatures a quest's goal needs to stand, whatever their faction: those a goal to
//// talk names (`QuestObjective.type.3`) and those in the reward pane of a goal to cast a
//// spell (`QuestObjective.type.11`), of the goals a quest lists.
////
//// ```text
//// Quest2 objective slots -> QuestObjective row -> type 3: data / type 11: reward pane -> creatures
//// ```

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/target_group
import gleam/list
import gleam/set

/// Each `#(Creature2 id, QuestObjective id)` of a creature a quest's goal needs to stand.
pub fn named_by_goals(tables tables: table_store.Tables) -> List(#(Int, Int)) {
  let listed =
    list.fold(quest2.all(tables), set.new(), fn(listed, quest) {
      list.fold(checklist_index.objective_ids(quest:), listed, set.insert)
    })
  use objective <- list.flat_map(
    list.filter(quest_objective.all(tables), fn(row) {
      set.contains(listed, row.id)
    }),
  )
  list.map(needed(tables:, objective:), fn(creature) {
    #(creature, objective.id)
  })
}

/// The creatures the goal needs: the one a talk goal names, or those of a type 11 goal's
/// reward pane. A goal of type 35 or 36 casts a spell too and needs none, since the client
/// has no rule of its own for it.
fn needed(
  tables tables: table_store.Tables,
  objective objective: QuestObjective,
) -> List(Int) {
  case objective_kind.talked_creature(objective_kind.of_row(objective)) {
    Ok(Creature2Id(creature)) -> [creature]
    Error(Nil) ->
      case objective_kind.is_type_11(objective) {
        True ->
          target_group.listed_creatures(
            tables:,
            group: quest_objective.target_group_id_reward_pane(objective).value,
          )
        False -> []
      }
  }
}

/// The Creature2 rows of `named_by_goals`.
pub fn standing_creatures(tables tables: table_store.Tables) -> set.Set(Int) {
  named_by_goals(tables:)
  |> list.map(fn(one) { one.0 })
  |> set.from_list
}
