//// The units of a checklist objective's reward pane that the objective counts beside those
//// of its own TargetGroup.
////
//// ```
//// QuestObjective type 14 ─▶ the creatures of its reward pane ─▶ those whose own columns
////                                                              name its quest and index
//// Creature2.prerequisiteIdPriority00..04, prerequisiteIdAnimState ─▶ type 94 ─▶ (quest, index)
//// ```
////
//// - **The pane** counts a unit of any objective's reward pane for the objective
////   (`0x140550c50.reward_pane`), and marks it whatever its checklist index
////   (`0x140550c50.reward_pane.list_place`).
//// - **The name**: a type 94 condition asks whether the objective at an index of a quest has
////   counted the unit (`Prerequisite.prerequisiteTypeId.94`). A pane also holds units that
////   another objective counts, whose condition names that objective's index
////   (`QuestObjective.14495.false_circuits`), so a pane unit counts here only when its own
////   condition names this one.
//// - **The columns**: the priority and animation state prerequisites alone, and a condition
////   of either comparison. A visibility prerequisite names the objective a unit is shown
////   for, which need not count it.
//// - **The rows**: the column's own Prerequisite row. A row it nests is not read (`gaps`).

import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, PrerequisiteId, QuestObjectiveId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/target_group
import gleam/bool
import gleam/dict.{type Dict}
import gleam/list
import gleam/option
import gleam/result

/// The PrerequisiteType of "the quest's checklist objective has counted the creature".
const target_counted_type = 94

const key: table_store.DerivedKey(Dict(Int, List(Creature2Id))) =
  table_store.DerivedKey("PaneChecklists")

/// The (quest id, objective index) pairs the type 94 conditions of the creature's priority
/// and animation state prerequisites name, each once. A prerequisite with no row names none.
pub fn names(
  tables tables: table_store.Tables,
  row row: Creature2,
) -> List(#(Int, Int)) {
  [
    row.prerequisite_id_anim_state,
    row.prerequisite_id_priority00,
    row.prerequisite_id_priority01,
    row.prerequisite_id_priority02,
    row.prerequisite_id_priority03,
    row.prerequisite_id_priority04,
  ]
  |> list.flat_map(fn(id) {
    prerequisite.get(tables:, id: PrerequisiteId(id))
    |> result.map(names_of)
    |> result.unwrap([])
  })
  |> list.unique
}

/// The (quest id, objective index) pairs of the row's type 94 conditions.
fn names_of(row: prerequisite.Prerequisite) -> List(#(Int, Int)) {
  [
    #(row.prerequisite_type_id0, row.object_id0, row.value0),
    #(row.prerequisite_type_id1, row.object_id1, row.value1),
    #(row.prerequisite_type_id2, row.object_id2, row.value2),
  ]
  |> list.filter_map(fn(condition) {
    case condition.0 == target_counted_type {
      True -> Ok(#(condition.1, condition.2))
      False -> Error(Nil)
    }
  })
}

/// The units each checklist objective's reward pane adds, as a value the tables' load builds
/// once. `objective_ids` gives the objectives of a quest in the order of their indexes
/// (`checklist_index.objective_ids`).
pub fn derivation(
  objective_ids objective_ids: fn(Quest2) -> List(Int),
) -> table_store.Derivation {
  table_store.derivation(key:, build: fn(tables) {
    Ok(
      list.fold(quest2.all(tables), dict.new(), fn(found, quest) {
        list.index_fold(
          objective_ids(quest),
          found,
          fn(found, objective_id, index) {
            case adds(tables:, objective_id:, name: #(quest.id, index)) {
              [] -> found
              units ->
                dict.upsert(found, objective_id, fn(before) {
                  option.unwrap(before, [])
                  |> list.append(units)
                  |> list.unique
                })
            }
          },
        )
      }),
    )
  })
}

/// The creatures of the reward pane of a type 14 objective whose columns name `name` and
/// that its own TargetGroup does not list.
fn adds(
  tables tables: table_store.Tables,
  objective_id objective_id: Int,
  name name: #(Int, Int),
) -> List(Creature2Id) {
  let found = {
    use row <- result.try(quest_objective.get(
      tables:,
      id: QuestObjectiveId(objective_id),
    ))
    use group <- result.map(
      objective_kind.used_each_group(objective_kind.of_row(row)),
    )
    let own = target_group.listed_creatures(tables:, group: group.value)
    let pane =
      target_group.listed_creatures(
        tables:,
        group: quest_objective.target_group_id_reward_pane(row).value,
      )
    use creature <- list.filter_map(pane)
    use <- bool.guard(when: list.contains(own, creature), return: Error(Nil))
    use unit <- result.try(creature2.get(tables:, id: Creature2Id(creature)))
    case list.contains(names(tables:, row: unit), name) {
      True -> Ok(Creature2Id(creature))
      False -> Error(Nil)
    }
  }
  result.unwrap(found, [])
}

/// The creatures of the objective's reward pane that it counts and that its own TargetGroup
/// does not list, in the pane's order; none for any other objective.
pub fn added(
  tables tables: table_store.Tables,
  objective_id objective_id: Int,
) -> List(Creature2Id) {
  dict.get(table_store.derived(tables:, key:), objective_id)
  |> result.unwrap([])
}

/// The condition rows the server does not follow to name a pane unit's objective.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest objectives",
      missing: "the count of a reward pane unit that names a use-each checklist only in a prerequisite row nested in another: whether such a shared row's unit belongs to the checklist is not shown",
    ),
  ]
}
