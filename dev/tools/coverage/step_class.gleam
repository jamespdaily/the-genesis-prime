//// The talk, use, choice and checklist objectives of the client's quests (QuestObjective types
//// 3, 12, 23, 14, 18 and 10 with a group), by what the placement does for each objective's
//// creature.
////
//// ```
//// objective ─▶ a checklist                          ─▶ a checklist's groups, below
////           ─▶ names no circle                      ─▶ without a circle
////           ─▶ its creature or group is not usable  ─▶ no creature row / names no creature
////           ─▶ a circle has no WorldLocation2 row   ─▶ circle without a row
////           ─▶ its circle's world holds no spawn    ─▶ in an empty world
////           ─▶ its creature is not started          ─▶ not started
////           ─▶ a stored row is in every circle's world ─▶ served
////           ─▶ a pair of it is stood                ─▶ placed
////           ─▶ otherwise (a choice no terminal names, in the training world) ─▶ no rule
////
//// checklist ─▶ counts more units than a mask holds  ─▶ count over indexes
////           ─▶ names no circle                      ─▶ without a circle
////           ─▶ its group lists no creature to stand ─▶ group not read / names no creature
////           ─▶ a stored row of its group's creature ─▶ served
////           ─▶ a unit stands, and a quest holds it  ─▶ placed
////           ─▶ no unit stands                       ─▶ why the first was left out
////           ─▶ otherwise (no quest holds it)        ─▶ no rule
//// ```
////
//// The measure asks `objective_spawn.step_outcomes`, so it cannot disagree with the placement.
//// An objective is closed when it is placed or served; a quest is closed when each of its
//// talk, use and choice objectives is. A checklist objective is in the groups and in no
//// quest count.

import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2
import genesis_prime/map/objective_spawn.{type StepGroup}
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// What the placement does for the steps: the objective ids of each group, the quests that
/// have a talk, use or choice objective, and those of them whose every such objective is closed.
pub type Placement {
  Placement(
    groups: List(#(StepGroup, List(Int))),
    quests: Int,
    quests_closed: Int,
  )
}

/// The groups in the order the coverage prints them.
const placement_order = [
  objective_spawn.StepPlaced,
  objective_spawn.StepServed,
  objective_spawn.StepNotStarted,
  objective_spawn.StepInEmptyWorld,
  objective_spawn.StepCircleWithoutRow,
  objective_spawn.StepNoCreatureRow,
  objective_spawn.StepNamesNoCreature,
  objective_spawn.StepWithoutCircle,
  objective_spawn.StepNoRule,
  objective_spawn.StepCountOverIndexes,
  objective_spawn.StepGroupNotRead,
]

/// The groups that stand a creature or need none.
const closed_groups = [objective_spawn.StepPlaced, objective_spawn.StepServed]

/// The placement's outcome for each step objective, given the stored rows: asks
/// `objective_spawn.step_outcomes`, so it cannot disagree with the placement.
pub fn placement(
  tables tables: store.Tables,
  stored stored: List(Row),
) -> Placement {
  let outcomes = objective_spawn.step_outcomes(tables:, stored:)
  let group_of =
    list.filter(outcomes, fn(outcome) { !outcome.checklist })
    |> list.map(fn(outcome) { #(outcome.objective_id, outcome.group) })
    |> dict.from_list
  let ids_where = fn(keep: fn(StepGroup) -> Bool) {
    list.filter(outcomes, fn(outcome) { keep(outcome.group) })
    |> list.map(fn(outcome) { outcome.objective_id })
  }
  // A quest's talk, use and choice objectives are its objectives that are not checklists.
  let quest_steps =
    list.filter_map(quest2.all(tables), fn(quest) {
      case
        list.filter_map(quest_row.objective_ids(quest:), fn(objective_id) {
          dict.get(group_of, objective_id)
        })
      {
        [] -> Error(Nil)
        groups -> Ok(groups)
      }
    })
  Placement(
    groups: list.map(placement_order, fn(group) {
      #(group, ids_where(fn(held) { held == group }))
    }),
    quests: list.length(quest_steps),
    quests_closed: list.count(quest_steps, fn(groups) {
      list.all(groups, fn(group) { list.contains(closed_groups, group) })
    }),
  )
}

/// The objective ids of this group.
pub fn placement_ids(
  placement placement: Placement,
  group group: StepGroup,
) -> List(Int) {
  list.key_find(placement.groups, group) |> result.unwrap([])
}

/// The plain name of a group, as the coverage prints it.
pub fn group_label(group group: StepGroup) -> String {
  case group {
    objective_spawn.StepPlaced -> "a creature stands at the circle, placed"
    objective_spawn.StepServed ->
      "a stored row of its creature is in the circle's world"
    objective_spawn.StepNotStarted ->
      "the creature is of a unit type the server does not start"
    objective_spawn.StepInEmptyWorld ->
      "the circle's world holds no stored spawn, listed and not placed"
    objective_spawn.StepCircleWithoutRow -> "a circle has no WorldLocation2 row"
    objective_spawn.StepNoCreatureRow -> "the creature has no Creature2 row"
    objective_spawn.StepNamesNoCreature ->
      "the group has no row or lists no creature"
    objective_spawn.StepWithoutCircle -> "the objective names no circle"
    objective_spawn.StepNoRule ->
      "a choice no terminal names, in the training world, or a checklist of no quest: the placement has no rule"
    objective_spawn.StepCountOverIndexes ->
      "a checklist that counts more units than the "
      <> int.to_string(quest_row.mask_bits)
      <> " checklist indexes of a mask"
    objective_spawn.StepGroupNotRead ->
      "a checklist whose group is no list of creatures or is the client's test group"
  }
}

/// The placement as the coverage output prints it.
pub fn render_placement(placement placement: Placement) -> String {
  let total =
    list.fold(placement.groups, 0, fn(sum, entry) { sum + list.length(entry.1) })
  let closed =
    list.fold(closed_groups, 0, fn(sum, group) {
      sum + list.length(placement_ids(placement:, group:))
    })
  string.join(
    list.flatten([
      [
        "Quest steps: "
        <> int.to_string(total)
        <> " objectives, by what the placement does for the creature of each:",
      ],
      list.map(placement.groups, fn(entry) {
        "- "
        <> group_label(entry.0)
        <> ": "
        <> int.to_string(list.length(entry.1))
        <> " objectives"
      }),
      [
        "- "
          <> int.to_string(closed)
          <> " objectives closed, "
          <> int.to_string(total - closed)
          <> " objectives open",
        "- "
          <> int.to_string(placement.quests_closed)
          <> " of the "
          <> int.to_string(placement.quests)
          <> " quests that have a talk, use or choice objective have every one closed",
      ],
    ]),
    "\n",
  )
}
