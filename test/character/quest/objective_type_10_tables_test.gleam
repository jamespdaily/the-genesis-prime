//// What the client's real QuestObjective rows of types 10 and 13 count
//// (`genesis_prime/character/quest/objective`), over every such row. Expected values come
//// from these places.
//// - `QuestObjective.type.10`, `QuestObjectiveCountsUnit` (`0x140550c50`): a type 10 row
////   with data 0 names no unit, and the client sets its progress only from the server; the
////   world event the server counts for a row whose data is a TargetGroup is the server's own
////   guess (a use or a kill of a unit of the group).
//// - `QuestObjective.type.13`: progress comes only from the server and the data names no
////   unit.
//// - `TargetGroup.type.1`: a group of that type names the creatures of its non-zero words;
////   the expected members are read from the group's own row, not from the rule under test.
////
//// The rows of types 10, 13 and 15 the server cannot count are told in
//// `objective.gaps()`, each line with the number of rows the tables hold.

import genesis_prime/character/quest/objective as rule
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2DifficultyId, Creature2Id, TargetGroupId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/target_group as target_group_row
import genesis_prime/shared/quest/objective_event.{Killed, Used}
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/client_tables
import support/quest_plan_support
import support/quest_support
import tools/owned_test
import unitest

/// The client's QuestObjective rows of a type, in table order.
fn rows_of_type(
  tables tables: table_store.Tables,
  type_ type_: Int,
) -> List(quest_objective.QuestObjective) {
  quest_objective.all(tables)
  |> list.filter(fn(row) { row.type_ == type_ })
}

/// The type 10 rows whose data is not 0 and names a TargetGroup row.
fn rows_with_a_group(
  tables tables: table_store.Tables,
) -> List(quest_objective.QuestObjective) {
  rows_of_type(tables:, type_: 10)
  |> list.filter(fn(row) {
    row.data != 0
    && target_group_row.get(tables:, id: TargetGroupId(row.data))
    |> result.is_ok
  })
}

/// The type 10 rows whose data is not 0 and names no TargetGroup row.
fn rows_with_no_group(
  tables tables: table_store.Tables,
) -> List(quest_objective.QuestObjective) {
  rows_of_type(tables:, type_: 10)
  |> list.filter(fn(row) {
    row.data != 0
    && target_group_row.get(tables:, id: TargetGroupId(row.data))
    |> result.is_error
  })
}

/// Whether the objective counts the unit of the creature as the event: a use (`by_use`) or a
/// kill.
fn counts(
  tables tables: table_store.Tables,
  row row: quest_objective.QuestObjective,
  creature creature: Int,
  by_use by_use: Bool,
) -> Bool {
  let target = quest_plan_support.unit_of(tables:, creature:)
  let event = case by_use {
    True ->
      Used(
        target:,
        checklist_index: 0,
        unit: quest_support.unit_ref(unit_id: 1),
        by_item: False,
      )
    False ->
      Killed(
        target:,
        checklist_index: 0,
        difficulty: Creature2DifficultyId(0),
        hostile: True,
      )
  }
  rule.counts(
    tables:,
    event:,
    quest_id: 0,
    index: 0,
    objective: quest_row.objective_of(tables:, row:),
    scripts: rule.no_rows(),
  )
}

/// The creatures of the table the group's own row names: the non-zero words of a type 1
/// group that have a Creature2 row.
fn members_of(
  tables tables: table_store.Tables,
  group group: Int,
) -> List(Int) {
  let assert Ok(row) = target_group_row.get(tables:, id: TargetGroupId(group))
    as "the row's data names a TargetGroup row"
  assert row.type_ == 1 as "the row's group is of type 1, which names creatures"
  [row.data0, row.data1, row.data2, row.data3, row.data4, row.data5, row.data6]
  |> list.filter(fn(word) {
    word != 0 && result.is_ok(creature2.get(tables, Creature2Id(word)))
  })
  |> list.sort(int.compare)
}

pub fn the_type_10_rows_with_data_0_and_the_type_13_rows_count_no_unit_for_a_use_or_a_kill_over_the_client_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let creatures = list.map(creature2.all(tables), fn(row) { row.id })
  // Control: the ten type 10 rows that name a type 1 group count exactly the creatures their
  // group's row names, by a use and by a kill, so a refusal below is the row's own and not a
  // rule that counts no unit at all.
  let with_a_group = rows_with_a_group(tables:)
  assert list.map(with_a_group, fn(row) { row.id })
    == [
      4489,
      7038,
      9820,
      15_858,
      16_257,
      16_300,
      16_337,
      16_438,
      16_476,
      19_132,
    ]
    as "the type 10 rows whose data names a TargetGroup row are the ten the tables hold"
  list.each(with_a_group, fn(row) {
    let members = members_of(tables:, group: row.data)
    list.each([True, False], fn(by_use) {
      let counted =
        list.filter(creatures, fn(creature) {
          counts(tables:, row:, creature:, by_use:)
        })
        |> list.sort(int.compare)
      assert counted == members
        as {
          "QuestObjective "
          <> int.to_string(row.id)
          <> " counts the creatures of its group, by "
          <> case by_use {
            True -> "a use"
            False -> "a kill"
          }
        }
    })
  })
  let counting_nothing =
    list.append(
      list.filter(rows_of_type(tables:, type_: 10), fn(row) { row.data == 0 }),
      rows_of_type(tables:, type_: 13),
    )
  assert list.length(counting_nothing) == 40
    as "the tables hold 37 type 10 rows with data 0 and 3 type 13 rows"
  list.each(counting_nothing, fn(row) {
    list.each([True, False], fn(by_use) {
      assert list.all(creatures, fn(creature) {
        !counts(tables:, row:, creature:, by_use:)
      })
        as {
          "QuestObjective "
          <> int.to_string(row.id)
          <> " names no unit, so counts no creature, by "
          <> case by_use {
            True -> "a use"
            False -> "a kill"
          }
        }
    })
  })
}

pub fn the_gap_lines_state_the_row_counts_of_type_10_13_and_15_as_the_tables_hold_them_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let told = fn(count: Int, rows: String) {
    let phrase = "the " <> int.to_string(count) <> " " <> rows
    assert list.any(rule.gaps(), fn(entry) {
      string.contains(entry.missing, phrase)
    })
      as { "a gap line says \"" <> phrase <> "\"" }
  }
  told(
    list.length(
      list.filter(rows_of_type(tables:, type_: 10), fn(row) { row.data == 0 }),
    ),
    "type 10 rows with data 0",
  )
  told(
    list.length(rows_with_no_group(tables:)),
    "type 10 rows whose data names no TargetGroup row",
  )
  told(list.length(rows_of_type(tables:, type_: 13)), "type 13 rows")
  told(list.length(rows_of_type(tables:, type_: 15)), "type 15 rows")
}

pub fn the_gap_names_the_type_10_rows_whose_group_may_hold_fewer_units_than_their_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let with_a_group = rows_with_a_group(tables:)
  assert rule.short_group_objectives != []
    as "the gap names the objectives that hold fewer units than their count"
  list.each(rule.short_group_objectives, fn(objective_id) {
    let assert Ok(row) =
      list.find(with_a_group, fn(row) { row.id == objective_id })
      as {
        "objective "
        <> int.to_string(objective_id)
        <> " is a type 10 row whose data names a TargetGroup row"
      }
    assert row.count > 1
      as {
        "objective "
        <> int.to_string(objective_id)
        <> " counts more than one unit, so one unit cannot finish it"
      }
    assert list.any(rule.gaps(), fn(entry) {
      string.contains(entry.missing, int.to_string(objective_id))
      && string.contains(entry.missing, "never reaches its count")
    })
      as {
        "a gap line says objective "
        <> int.to_string(objective_id)
        <> " never reaches its count"
      }
  })
  // The one-unit objective 16438 has its count of units since the placement stands checklist
  // units (`objective_spawn`), so the line asks only about the spawn data of those still short.
  assert list.any(rule.gaps(), fn(entry) {
    string.contains(entry.missing, "the world database's spawns for them")
  })
    as "a gap line asks whether the spawn data of the short objectives is incomplete"
}
