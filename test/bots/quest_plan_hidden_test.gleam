//// The quest bot's plan for a goal whose units the server hides at every list place until
//// an optional goal of the quest has counted one. Expected values come from these rows.
//// - Quest2 8025 (Dominion) and 8848 (Exile), "Refrigerator Raiders": slot 0 the checklist
////   of 6 sample tubes (QuestObjective 14504, 15882), slot 1 the optional checklist of 6
////   refrigerators (16140, 16136), slot 2 a hidden item the server finishes (16145, 16147).
////   The refrigerators are Creature2 50989 and 51176, the tubes 51030 and 51319.
//// - The tubes' `prerequisiteIdVisibility` is Prerequisite 20957 (22090): the checklist
////   counts this place of the quest's objective index 1, the refrigerators, and not of
////   index 0, the tubes (type 94).

import bots/quest_plan.{type Action, Press, PressOneOf, TurnIn}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_plan_support
import tools/owned_test
import unitest

/// A side's quest with the creatures of its refrigerators and tubes, and the prerequisite
/// that hides a tube.
type Side {
  Side(quest: Int, refrigerator: Int, tube: Int, prerequisite: Int)
}

const sides = [
  Side(quest: 8025, refrigerator: 50_989, tube: 51_030, prerequisite: 20_957),
  Side(quest: 8848, refrigerator: 51_176, tube: 51_319, prerequisite: 22_090),
]

const tubes = 0

const refrigerators = 1

/// The plan's next action over the tables for the quest held with this stored progress.
fn planned(
  tables tables: table_store.Tables,
  quest quest: Int,
  credits credits: List(#(Int, Int)),
) -> Action {
  quest_plan.next(
    sources: quest_plan_support.sources_over(tables:),
    log: quest_plan_support.heard(quest_plan_support.holding(quest:, credits:)),
  )
}

/// The slot and the creature of a press of one creature.
fn pressed(action action: Action) -> #(Int, Int) {
  case action {
    Press(slot:, creature:, ..) -> #(slot, creature)
    PressOneOf(slot:, ways: [way], ..) -> #(slot, way.creature)
    _ -> panic as { "no press of one creature: " <> string.inspect(action) }
  }
}

pub fn a_goal_whose_units_are_hidden_asks_the_optional_goal_that_shows_them_test() -> Nil {
  use <- owned_test.run(60_000)
  use side <- list.each(sides)
  assert pressed(
      planned(tables: fixture_tables.shared(), quest: side.quest, credits: []),
    )
    == #(refrigerators, side.refrigerator)
    as int.to_string(side.quest)
}

pub fn an_opened_refrigerator_turns_the_plan_to_its_tube_test() -> Nil {
  use <- owned_test.run(60_000)
  use side <- list.each(sides)
  let tables = fixture_tables.shared()
  // The refrigerators opened and the tubes taken, as the masks of their places.
  let rows = [
    #("the first refrigerator opened", 1, 0, #(tubes, side.tube)),
    #("its tube taken", 1, 1, #(refrigerators, side.refrigerator)),
    #("the fourth refrigerator opened", 9, 1, #(tubes, side.tube)),
    #("five tubes taken", 31, 31, #(refrigerators, side.refrigerator)),
  ]
  list.each(rows, fn(row) {
    let #(reason, opened, taken, expected) = row
    let credits = [#(tubes, taken), #(refrigerators, opened)]
    assert pressed(planned(tables:, quest: side.quest, credits:)) == expected
      as { int.to_string(side.quest) <> ", " <> reason }
  })
  // With the sixth tube the server counts the hidden item and tells the quest achieved.
  let log =
    quest_plan_support.heard(
      list.append(
        quest_plan_support.holding(quest: side.quest, credits: [
          #(tubes, 63),
          #(refrigerators, 63),
          #(2, 6),
        ]),
        [quest_plan_support.told(quest: side.quest, state: 2)],
      ),
    )
  let action =
    quest_plan.next(sources: quest_plan_support.sources_over(tables:), log:)
  let assert TurnIn(quest_id:, ..) = action as string.inspect(action)
  assert quest_id == side.quest
}

pub fn a_hidden_unit_no_optional_goal_shows_keeps_its_own_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  use side <- list.each(sides)
  // The row is planted to count the hidden item of slot 2, which is not optional, in place
  // of the refrigerators: opening one then shows no tube.
  use tables <- fixture_tables.changed(
    table: "Prerequisite",
    id: side.prerequisite,
    with: [#("value0", Integer(2))],
  )
  assert pressed(planned(tables:, quest: side.quest, credits: []))
    == #(tubes, side.tube)
    as int.to_string(side.quest)
}

pub fn a_goal_with_a_unit_in_sight_asks_no_optional_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  use side <- list.each(sides)
  use tables <- fixture_tables.changed(table: "Creature2", id: side.tube, with: [
    #("prerequisiteIdVisibility", Integer(0)),
  ])
  assert pressed(planned(tables:, quest: side.quest, credits: []))
    == #(tubes, side.tube)
    as int.to_string(side.quest)
}

/// The quest id when, with every other required slot of the quest done, the plan asks one of
/// its optional slots; none for a quest with no optional objective.
fn asks_an_optional_slot(
  tables tables: table_store.Tables,
  sources sources: quest_plan.Sources,
  quest quest: Int,
) -> Result(Int, Nil) {
  let objectives = case quest_row.quest_of(tables:, id: quest) {
    Ok(row) -> list.index_map(row.objectives, fn(one, slot) { #(slot, one) })
    Error(_) -> []
  }
  let #(optional, required) =
    list.partition(objectives, fn(entry) {
      quest_row.has_flag(
        flags: { entry.1 }.flags,
        flag: quest_row.optional_flag,
      )
    })
  let optional = list.map(optional, fn(entry) { entry.0 })
  let asks = fn(open: Int) {
    let credits =
      list.filter_map(required, fn(entry) {
        case entry.0 == open {
          True -> Error(Nil)
          False ->
            Ok(#(
              entry.0,
              quest_plan_support.done_progress_in(
                tables:,
                quest:,
                slot: entry.0,
              ),
            ))
        }
      })
    let log =
      quest_plan_support.heard(quest_plan_support.holding(quest:, credits:))
    case quest_plan.next(sources:, log:) {
      Press(slot:, ..) | PressOneOf(slot:, ..) -> list.contains(optional, slot)
      _ -> False
    }
  }
  case optional != [] && list.any(required, fn(entry) { asks(entry.0) }) {
    True -> Ok(quest)
    False -> Error(Nil)
  }
}

pub fn the_quests_opened_through_an_optional_goal_are_these_test() -> Nil {
  use <- unitest.guard(client_tables.present())
  use <- owned_test.run(600_000)
  let tables = client_tables.shared()
  let sources = quest_plan_support.sources_over(tables:)
  let asked =
    quest2.all(tables)
    |> list.filter_map(fn(row) {
      asks_an_optional_slot(tables:, sources:, quest: row.id)
    })
    |> set.from_list
    |> set.to_list
    |> list.sort(int.compare)
  assert asked == [8025, 8848]
}
