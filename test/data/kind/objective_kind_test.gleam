//// The decode of a QuestObjective row's `type` and `data` into one kind
//// (genesis_prime/data/kind/objective_kind). Expected values and their sources:
//// - What each type is and what its data names: the fact `QuestObjective.type.N`
////   for each N (type 13 has no record of its own; `0x1405517a0` and `0x140550c50`
////   name it with 10, 14 and 18); type 0 is the objective `0x140553790` always
////   reaches.
//// - The kill types 2, 8, 15, 16 and 46: `0x140550c50` ("sets the kill result") and
////   `0x1406113b0`.
//// - The checklist types 10, 13, 14, 18 and, by their PathSoldierActivate row's
////   mode, 27 and 28: `0x1405517a0`.
//// - The types the client's QuestObjective table uses, counted from the extracted
////   table: 40 types, 26 of them with a variant.

import genesis_prime/data/kind/objective_kind.{
  type Kind, CastSpell, ChecklistActivate, ChecklistTalk, ChecklistUse,
  CollectItem, CollectVirtualItem, CraftItem, FinishQuest, GroupOf,
  KillByCluster, KillByDifficulty, KillCreature, KillGroup, LearnTradeskills,
  ObtainSchematic, OneCreature, Placeholder, ReachPlace, Scripted,
  ServerChecklist, ServerGroupChecklist, TalkTo, Unconditional, UnitOfSoldier,
  UnitsOfGroup, Unread, UseCreature, UseGroup, VisitZone,
}
import genesis_prime/data/table/id.{
  Creature2DifficultyId, Creature2Id, Item2Id, PathSoldierActivateId, Quest2Id,
  QuestObjectiveId, Spell4Id, TargetGroupId, TradeskillSchematic2Id,
  VirtualItemId, WorldZoneId,
}
import genesis_prime/data/table/path_soldier_activate
import genesis_prime/data/table/quest_objective
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/list
import support/client_tables
import support/fixture_tables
import tools/owned_test
import unitest

/// A data value no table row needs to hold: the kind must carry it through.
const data = 7777

fn numbers_to_60() -> List(Int) {
  int.range(from: 0, to: 61, with: [], run: list.prepend) |> list.reverse
}

pub fn objective_kind_decodes_each_handled_type_to_its_variant_test() -> Nil {
  use <- owned_test.run(10_000)
  let expected: List(#(Int, Kind)) = [
    #(0, Unconditional),
    #(2, KillCreature(Creature2Id(data))),
    #(3, TalkTo(Creature2Id(data))),
    #(4, CollectItem(Item2Id(data))),
    #(5, Scripted),
    #(8, KillGroup(TargetGroupId(data))),
    #(10, ServerGroupChecklist(TargetGroupId(data))),
    #(11, CastSpell(Spell4Id(data))),
    #(12, UseCreature(Creature2Id(data))),
    #(13, ServerChecklist),
    #(14, ChecklistUse(TargetGroupId(data))),
    #(15, KillByCluster(cluster: data)),
    #(16, KillGroup(TargetGroupId(data))),
    #(17, VisitZone(WorldZoneId(data))),
    #(18, ChecklistTalk(TargetGroupId(data))),
    #(22, ReachPlace),
    #(23, UseGroup(TargetGroupId(data))),
    #(24, FinishQuest(Quest2Id(data))),
    #(27, ChecklistActivate(PathSoldierActivateId(data))),
    #(28, ChecklistActivate(PathSoldierActivateId(data))),
    #(31, Placeholder),
    #(32, CollectVirtualItem(VirtualItemId(data))),
    #(33, CraftItem(TradeskillSchematic2Id(data))),
    #(35, CastSpell(Spell4Id(data))),
    #(36, CastSpell(Spell4Id(data))),
    // QuestObjective row 9305: type 38, data 272 (a work order for a schematic).
    #(38, ObtainSchematic(TradeskillSchematic2Id(data))),
    #(46, KillByDifficulty(Creature2DifficultyId(data))),
  ]
  list.each(expected, fn(entry) {
    let #(type_number, kind) = entry
    assert objective_kind.kind_of(type_number:, data:) == kind
      as {
        "QuestObjective.type."
        <> int.to_string(type_number)
        <> " decodes to its variant with its data"
      }
  })
  assert objective_kind.kind_of(type_number: 10, data: 0) == ServerChecklist
    as "QuestObjective.type.10 with data 0 names no group: a checklist the server alone fills"
}

pub fn objective_kind_gives_unread_the_number_for_a_type_it_does_not_handle_test() -> Nil {
  use <- owned_test.run(10_000)
  assert objective_kind.kind_of(type_number: 25, data:) == Unread(25)
    as "QuestObjective.type.25 (win a Soldier event) is a type no rule reads"
  assert objective_kind.kind_of(type_number: 39, data:) == Unread(39)
    as "QuestObjective.type.39 is a type no rule reads"
}

pub fn objective_kind_eight_and_sixteen_decode_alike_test() -> Nil {
  use <- owned_test.run(10_000)
  assert objective_kind.kind_of(type_number: 16, data:)
    == objective_kind.kind_of(type_number: 8, data:)
    as "QuestObjective.type.16: a kill of a unit of a TargetGroup, the same as type 8"
}

pub fn objective_kind_kill_kinds_are_exactly_2_8_15_16_46_test() -> Nil {
  use <- owned_test.run(10_000)
  let kills =
    list.filter(numbers_to_60(), fn(type_number) {
      objective_kind.is_kill(objective_kind.kind_of(type_number:, data:))
    })
  assert kills == [2, 8, 15, 16, 46]
    as "0x140550c50 sets the kill result for types 2, 8 and 16, 15 and 46 and no other; 0x1406113b0 names the same five"
}

pub fn objective_kind_checklist_kinds_are_10_13_14_18_and_the_path_soldier_pair_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let rows = path_soldier_activate.all(tables)
  let counting_bits = fn(row: path_soldier_activate.PathSoldierActivate) {
    row.soldier_activate_mode_enum == 1 || row.soldier_activate_mode_enum == 2
  }
  let assert [soldier_activate_with_bits, ..] = list.filter(rows, counting_bits)
    as "the fixture holds a PathSoldierActivate row of mode 1 or 2"
  let assert [soldier_activate_without_bits, ..] =
    list.filter(rows, fn(row) { !counting_bits(row) })
    as "the fixture holds a PathSoldierActivate row of another mode"
  let id_of = fn(row: path_soldier_activate.PathSoldierActivate) { row.id }
  list.each([10, 13, 14, 18], fn(type_number) {
    assert objective_kind.is_checklist(
      tables:,
      kind: objective_kind.kind_of(type_number:, data: 0),
    )
      as {
        "0x1405517a0: type "
        <> int.to_string(type_number)
        <> " is a checklist whatever its data"
      }
  })
  list.each([27, 28], fn(type_number) {
    assert objective_kind.is_checklist(
      tables:,
      kind: objective_kind.kind_of(
        type_number:,
        data: id_of(soldier_activate_with_bits),
      ),
    )
      as {
        "0x1405517a0: type "
        <> int.to_string(type_number)
        <> " is a checklist when its PathSoldierActivate row's mode is 1 or 2"
      }
    assert !objective_kind.is_checklist(
      tables:,
      kind: objective_kind.kind_of(
        type_number:,
        data: id_of(soldier_activate_without_bits),
      ),
    )
      as {
        "0x1405517a0: type "
        <> int.to_string(type_number)
        <> " is no checklist when its row's mode is not 1 or 2"
      }
    assert !objective_kind.is_checklist(
      tables:,
      kind: objective_kind.kind_of(type_number:, data: 999_999_999),
    )
      as {
        "0x1405517a0: type "
        <> int.to_string(type_number)
        <> " is no checklist when no PathSoldierActivate row is named"
      }
  })
  assert objective_kind.is_checklist(
    tables:,
    kind: objective_kind.kind_of(type_number: 10, data:),
  )
    as "0x1405517a0: type 10 is a checklist when its data names a group, as it is when its data is 0"
  let others =
    list.filter(numbers_to_60(), fn(type_number) {
      !list.contains([10, 13, 14, 18, 27, 28], type_number)
    })
  list.each(others, fn(type_number) {
    assert !objective_kind.is_checklist(
      tables:,
      kind: objective_kind.kind_of(
        type_number:,
        data: id_of(soldier_activate_with_bits),
      ),
    )
      as {
        "0x1405517a0: no other type is a checklist; type "
        <> int.to_string(type_number)
        <> " is not"
      }
  })
}

/// The types of the client's QuestObjective table no rule reads (the table holds 40
/// types; the other 26 have a variant).
const unread_types = [9, 19, 20, 21, 25, 29, 37, 39, 40, 41, 42, 44, 47, 48]

pub fn objective_kind_has_a_variant_for_every_type_the_real_tables_use_that_the_code_reads_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = quest_objective.all(tables)
  assert rows != [] as "the client's table holds quest objectives"
  let types = list.unique(list.map(rows, fn(row) { row.type_ }))
  assert list.length(types) == 40
    as "QuestObjective.tbl holds 40 distinct types (counted over its 10031 rows)"
  let unread =
    list.filter(types, fn(type_number) {
      objective_kind.of_row(row_of_type(rows:, type_number:))
      == Unread(type_number:)
    })
    |> list.sort(by: int.compare)
  assert unread == unread_types
    as "the types of the table with no variant are the listed ones; a type that gains a variant leaves the list, and a new type in the table joins it or gets a variant"
}

fn row_of_type(
  rows rows: List(quest_objective.QuestObjective),
  type_number type_number: Int,
) -> quest_objective.QuestObjective {
  let assert Ok(row) = list.find(rows, fn(row) { row.type_ == type_number })
    as "a row of the type"
  row
}

/// Asserts an accessor answers `Ok` with the listed value for the listed types, and
/// `Error(Nil)` for every other type number.
fn assert_answers(
  accessor accessor: fn(Kind) -> Result(a, Nil),
  yes yes: List(#(Int, a)),
  evidence evidence: String,
) -> Nil {
  list.each(numbers_to_60(), fn(type_number) {
    let expected = case list.key_find(yes, type_number) {
      Ok(value) -> Ok(value)
      Error(Nil) -> Error(Nil)
    }
    assert accessor(objective_kind.kind_of(type_number:, data:)) == expected
      as { "type " <> int.to_string(type_number) <> ": " <> evidence }
  })
}

pub fn objective_kind_difficulty_kill_names_its_rank_from_data_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_answers(
    accessor: objective_kind.kills_by_difficulty,
    yes: [#(46, Creature2DifficultyId(data))],
    evidence: "QuestObjective.type.46 compares the unit's Creature2Difficulty id with the data (0x140550c50); no other type does",
  )
  assert objective_kind.kills_by_difficulty(objective_kind.kind_of(
      type_number: 46,
      data: 6,
    ))
    == Ok(Creature2DifficultyId(6))
    as "the data 6 of QuestObjective 18972 is the rank Prime"
  assert objective_kind.is_counted(46)
    as "a kill advances a type 46 objective (0x140550c50)"
  assert !objective_kind.is_counted(15)
    as "no kill advances a type 15 objective: the server holds no cluster of a unit"
}

pub fn objective_kind_used_creature_is_type_12_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_answers(
    accessor: objective_kind.used_creature,
    yes: [#(12, Creature2Id(data))],
    evidence: "QuestObjective.type.12 is a use of the Creature2 its data names",
  )
}

pub fn objective_kind_visited_zone_is_type_17_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_answers(
    accessor: objective_kind.visited_zone,
    yes: [#(17, WorldZoneId(data))],
    evidence: "QuestObjective.type.17 is a visit of the WorldZone its data names",
  )
}

pub fn objective_kind_cast_spell_covers_types_11_35_36_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_answers(
    accessor: objective_kind.cast_spell,
    yes: [#(11, Spell4Id(data)), #(35, Spell4Id(data)), #(36, Spell4Id(data))],
    evidence: "QuestObjective.type.11, .type.35 and .type.36 each name the Spell4 their data holds; the client has no rule of its own for 35 and 36, so they follow the cast objective",
  )
}

pub fn objective_kind_counts_types_35_36_test() -> Nil {
  use <- owned_test.run(10_000)
  assert objective_kind.is_counted(type_number: 35)
    as "QuestObjective.type.35 is advanced by the cast rule"
  assert objective_kind.is_counted(type_number: 36)
    as "QuestObjective.type.36 is advanced by the cast rule"
  assert !objective_kind.is_counted(type_number: 13)
    as "type 13 stays uncounted: its progress comes only from the server"
  assert !objective_kind.is_counted(type_number: 21)
    as "type 21 stays uncounted: no variant reads it"
}

pub fn objective_kind_used_group_is_type_23_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_answers(
    accessor: objective_kind.used_group,
    yes: [#(23, TargetGroupId(data))],
    evidence: "QuestObjective.type.23 is a use of a unit of the TargetGroup its data names",
  )
}

pub fn objective_kind_used_checklist_group_is_type_10_with_data_or_14_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_answers(
    accessor: objective_kind.used_checklist_group,
    yes: [#(10, TargetGroupId(data)), #(14, TargetGroupId(data))],
    evidence: "QuestObjective.type.14 is a use of each unit of the TargetGroup its data names, counted as bits (0x1405517a0), and so is QuestObjective.type.10 when its data is not 0",
  )
}

pub fn objective_kind_placed_target_is_a_kill_of_type_2_8_or_16_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_answers(
    accessor: objective_kind.placed_target,
    yes: [
      #(2, OneCreature(Creature2Id(data))),
      #(8, GroupOf(TargetGroupId(data))),
      #(16, GroupOf(TargetGroupId(data))),
    ],
    evidence: "QuestObjective.type.2 names a Creature2 and QuestObjective.type.8 and QuestObjective.type.16 a TargetGroup to kill; no other type names a unit to place",
  )
}

pub fn objective_kind_checklist_target_is_a_group_for_10_14_and_18_and_a_soldier_for_27_and_28_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_answers(
    accessor: objective_kind.checklist_target,
    yes: [
      #(10, UnitsOfGroup(TargetGroupId(data))),
      #(14, UnitsOfGroup(TargetGroupId(data))),
      #(18, UnitsOfGroup(TargetGroupId(data))),
      #(27, UnitOfSoldier(PathSoldierActivateId(data))),
      #(28, UnitOfSoldier(PathSoldierActivateId(data))),
    ],
    evidence: "0x1405517a0 counts 14 and 18 by the units of the TargetGroup in the data (QuestObjective.type.14, QuestObjective.type.18) and 27 and 28 by the unit of the PathSoldierActivate row in the data (QuestObjective.type.28); 10 counts by the units of the TargetGroup in its data when that is not 0 (the server's guess, QuestObjective.type.10 names no event), and 13 takes its progress from the server only",
  )
}

pub fn a_type_10_row_with_a_group_decodes_to_a_group_checklist_and_the_other_type_10_and_13_rows_do_not_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let group = TargetGroupId(1322)
  let grouped = objective_kind.kind_of(type_number: 10, data: group.value)
  assert grouped == ServerGroupChecklist(group)
    as "QuestObjective 4489: type 10 with data 1322 names the TargetGroup 1322"
  assert objective_kind.is_checklist(tables:, kind: grouped)
    as "0x1405517a0: a type 10 objective is a checklist"
  assert objective_kind.used_checklist_group(grouped) == Ok(group)
    as "the units of the group are the bits of the checklist"
  assert objective_kind.checklist_target(grouped) == Ok(UnitsOfGroup(group))
    as "a bit is a unit of the group"
  list.each([#(10, 0), #(13, 0), #(13, group.value)], fn(row) {
    let kind = objective_kind.kind_of(type_number: row.0, data: row.1)
    let name =
      "type " <> int.to_string(row.0) <> " data " <> int.to_string(row.1)
    assert kind == ServerChecklist
      as { name <> " names no group: a checklist the server alone fills" }
    assert objective_kind.is_checklist(tables:, kind:)
      as { name <> " is a checklist (0x1405517a0)" }
    assert objective_kind.used_checklist_group(kind) == Error(Nil)
      as { name <> " has no group to use" }
    assert objective_kind.checklist_target(kind) == Error(Nil)
      as { name <> " has no unit to target" }
  })
  assert objective_kind.is_counted(10)
    as "a type 10 objective with a group is advanced by a unit's use or kill"
  assert !objective_kind.is_counted(13)
    as "no event advances a type 13 objective"
}

pub fn type_38_rows_decode_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows =
    list.filter(quest_objective.all(tables), fn(row) { row.type_ == 38 })
  assert rows != [] as "QuestObjective.tbl holds type 38 rows (2520 of them)"
  list.each(rows, fn(row) {
    let objective = quest_row.objective_of(tables:, row:)
    assert objective.kind == ObtainSchematic(TradeskillSchematic2Id(row.data))
      as {
        "QuestObjective row "
        <> int.to_string(row.id)
        <> ": the data of a type 38 row is a schematic id (TradeskillContainer.lua OnLocateAchievement)"
      }
    assert quest_row.needed(objective:) == row.count
      as {
        "0x140551840: row "
        <> int.to_string(row.id)
        <> " needs its count (the percent rule covers only types 2, 8, 15, 16, 46)"
      }
    assert !objective.checklist
      as { "0x1405517a0: row " <> int.to_string(row.id) <> " is no checklist" }
  })
}

pub fn a_type_37_objective_is_read_as_learning_tradeskills_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // QuestObjective.type.37: the four rows of the quests "Learning Your Trades" (9019, 9022,
  // 9023, 9024), each with data 0 and count 2.
  list.each([16_213, 16_221, 16_222, 16_223], fn(id) {
    let assert Ok(row) = quest_objective.get(tables:, id: QuestObjectiveId(id))
      as "the fixture holds the row"
    assert objective_kind.of_row(row) == LearnTradeskills
      as {
        "QuestObjective row "
        <> int.to_string(id)
        <> " of type 37 is read as learning tradeskills, not left unread"
      }
  })
  assert objective_kind.is_counted(37)
    as "the server advances a type 37 objective, so the coverage measure counts it"
}
