//// The creatures the creature_set table seeds, over the client's real tables: each counts
//// for its own quest objective and no other, and no TargetGroup a client row reads holds
//// its set value but the objective's own. Expected values come from these places.
//// - `TargetGroup.type.9`: a type 9 group holds a unit whose creature-set value is one of
////   its non-zero words, so a creature carrying the set value of a word is in every group
////   that holds the word. `QuestObjectiveCountsUnit` (`0x140550c50`) counts a unit of a
////   type 8 or 16 objective's data group or of its reward pane.
//// - The objectives and quests below are read from the client's Quest2 and QuestObjective
////   rows (quests 3797, 4536, 5347, 5397, 9426 and 9475); the creatures are each
////   objective's creatures as the migration seeds them, with the source of each row marked
////   there (a retail record of the objective's creature, or the server's own choice).
//// - The consumers of a TargetGroup are the client's columns that name the table
////   (`reference.referenced_table` over the schemas the server's generator read), named
////   here by hand as the first list and computed from the schemas as the second; a
////   QuestObjective's data of a group kind and a Prerequisite's value of type 44
////   (`Prerequisite.prerequisiteTypeId.44`) are the two untyped ones.
//// - QuestObjectives 8895 (quest 5853), 11515 and 11516 (quest 6671) are type 18, a talk to a
////   member of their group, so their creatures are counted with a talk. Creature2 34846 has no
////   spawn in the world database; its spawns are a migration's.
//// - QuestObjectives 7911 (quest 5348), 14171 (quest 7896) and 14538 (quest 8040) are type
////   32 (a virtual item) that no creature links, with the pane groups 6209 and 7090, both type
////   9. A kill feeds such a goal only where the server counts it (`virtual_pane`, its marked
////   guess). The two Toxic creatures of 5347 carry 22680, a word of 6209; the five of
////   Jabbithole's "Xenophobia" pages carry 50243, a word of 7090.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/virtual_pane
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/loader/tbl_file
import genesis_prime/data/world/target_group
import genesis_prime/root/table_loader/table
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/quest/quest_row
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/content_support
import support/creature_set_support
import support/database_support
import support/route_world_data
import support/whole_data
import tools/owned_test
import tools/table_generator/naming
import tools/table_generator/reference
import tools/table_rows
import unitest

/// A seeded creature, the objective it counts for and the quest that holds the objective: an
/// objective a kill counts for, or one a talk does.
type Seeded {
  Seeded(quest: Int, objective: Int, creature: Int)
  Talked(quest: Int, objective: Int, creature: Int)
}

const seeded = [
  Seeded(quest: 3797, objective: 4918, creature: 51_126),
  Seeded(quest: 4536, objective: 6176, creature: 16_632),
  Seeded(quest: 5347, objective: 7898, creature: 23_301),
  Seeded(quest: 5347, objective: 7898, creature: 23_302),
  Seeded(quest: 5397, objective: 7941, creature: 22_456),
  Seeded(quest: 5397, objective: 7941, creature: 23_656),
  Seeded(quest: 5397, objective: 7941, creature: 23_657),
  Seeded(quest: 5397, objective: 7941, creature: 22_458),
  Seeded(quest: 5397, objective: 7941, creature: 23_658),
  Seeded(quest: 5397, objective: 7941, creature: 23_519),
  Seeded(quest: 5397, objective: 7941, creature: 22_460),
  Seeded(quest: 5397, objective: 7941, creature: 23_660),
  Seeded(quest: 9426, objective: 17_983, creature: 23_589),
  Seeded(quest: 9426, objective: 17_983, creature: 29_639),
  Seeded(quest: 9426, objective: 17_983, creature: 9634),
  Seeded(quest: 9426, objective: 17_983, creature: 9633),
  Seeded(quest: 9426, objective: 17_983, creature: 23_588),
  Seeded(quest: 9426, objective: 17_983, creature: 61_532),
  Seeded(quest: 9426, objective: 17_983, creature: 15_756),
  Seeded(quest: 9426, objective: 17_983, creature: 23_427),
  Seeded(quest: 9475, objective: 18_095, creature: 59_015),
  Seeded(quest: 9475, objective: 18_095, creature: 59_017),
  Talked(quest: 5853, objective: 8895, creature: 34_846),
  Talked(quest: 6671, objective: 11_515, creature: 31_523),
  Talked(quest: 6671, objective: 11_515, creature: 31_524),
  Talked(quest: 6671, objective: 11_516, creature: 31_525),
  Talked(quest: 6671, objective: 11_516, creature: 31_526),
  Seeded(quest: 5348, objective: 7911, creature: 23_301),
  Seeded(quest: 5348, objective: 7911, creature: 23_302),
  Seeded(quest: 7896, objective: 14_171, creature: 56_489),
  Seeded(quest: 7896, objective: 14_171, creature: 56_490),
  Seeded(quest: 7896, objective: 14_171, creature: 38_079),
  Seeded(quest: 7896, objective: 14_171, creature: 38_082),
  Seeded(quest: 7896, objective: 14_171, creature: 38_083),
  Seeded(quest: 8040, objective: 14_538, creature: 56_489),
  Seeded(quest: 8040, objective: 14_538, creature: 56_490),
  Seeded(quest: 8040, objective: 14_538, creature: 38_079),
  Seeded(quest: 8040, objective: 14_538, creature: 38_082),
  Seeded(quest: 8040, objective: 14_538, creature: 38_083),
]

/// The columns the brief names as the places a TargetGroup is read from: file, table and
/// column of each.
const named_consumers = [
  #("Challenge", "Challenge", "targetGroupIdRewardPane"),
  #("PathExplorerActivate", "PathExplorerActivate", "targetGroupId"),
  #("PathExplorerDoor", "PathExplorerDoor", "targetGroupIdActivate"),
  #("PathExplorerDoor", "PathExplorerDoor", "targetGroupIdKill"),
  #("PathExplorerScavengerClue", "PathExplorerScavengerClue", "targetGroupId"),
  #("PathScientistFieldStudy", "PathScientistFieldStudy", "targetGroupId"),
  #("PathSoldierActivate", "PathSoldierActivate", "targetGroupId"),
  #("PathSoldierAssassinate", "PathSoldierAssassinate", "targetGroupId"),
  #("PathSoldierSWAT", "PathSoldierSWAT", "targetGroupId"),
  #("PublicEventObjective", "PublicEventObjective", "targetGroupIdRewardPane"),
  #("QuestObjective", "QuestObjective", "targetGroupIdRewardPane"),
  #("Spell4Base", "Spell4Base", "targetGroupIdAoeGroup"),
  #("Spell4Base", "Spell4Base", "targetGroupIdCastGroup"),
]

/// The rows of the objectives a kill counts for: the counted virtual-item goals over these
/// standing creatures, and no other script row.
fn counted_panes(
  tables tables: table_store.Tables,
  standing standing: set.Set(Int),
  sets sets: creature_set.Sets,
) -> objective.ScriptRows {
  objective.ScriptRows(
    ..objective.no_rows(),
    virtual_panes: virtual_pane.objectives(slots: virtual_pane.counted(
      tables:,
      standing:,
      sets:,
      touched: set.new(),
    )),
  )
}

/// The TargetGroup ids an objective's data names, by the kind's own readers.
fn data_groups(kind: objective_kind.Kind) -> List(Int) {
  [
    objective_kind.placed_target(kind)
      |> result.try(fn(placed) {
        case placed {
          objective_kind.GroupOf(target_group_id:) -> Ok(target_group_id)
          objective_kind.OneCreature(_) -> Error(Nil)
        }
      }),
    objective_kind.used_group(kind),
    objective_kind.used_checklist_group(kind),
    objective_kind.talked_checklist_group(kind),
  ]
  |> list.filter_map(result.map(_, fn(group) { group.value }))
}

fn objectives_of(
  tables tables: table_store.Tables,
  quest quest: Int,
) -> List(#(Int, quest_row.Objective)) {
  let assert Ok(row) = quest_row.quest_of(tables:, id: quest)
    as "the client's Quest2 holds the quest"
  list.index_map(row.objectives, fn(row, index) { #(index, row) })
}

pub fn every_seeded_creature_counts_for_its_objective_and_for_no_other_of_its_quest_test() -> Nil {
  // deadline: the client's whole tables and a migrated database are read once
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.route_data()])
  let tables = client_tables.shared()
  let rows = creature_set_support.migrated_rows()
  let sets = creature_set.taken_of(rows:, tables:)
  assert dict.size(sets.by_creature) == list.length(rows)
    as "every row of the table is one the load takes"
  assert set.from_list(dict.keys(sets.by_creature))
    == set.from_list(list.map(seeded, fn(entry) { entry.creature }))
    as "the table seeds exactly the creatures this test names"
  let stored =
    route_world_data.lines_of(file: "spawn.tsv")
    |> list.map(fn(fields) {
      let assert [_, _, creature_id, ..] = fields
        as "a spawn row has its columns"
      route_world_data.whole(creature_id)
    })
    |> list.append(
      content_support.stored_spawns(
        database: database_support.new_database(on: database_support.shared()),
      )
      |> list.map(fn(row) { row.creature_id }),
    )
    |> set.from_list
  let scripts = counted_panes(tables:, standing: stored, sets:)
  list.each(seeded, fn(entry) {
    let #(quest, own, creature) = #(
      entry.quest,
      entry.objective,
      entry.creature,
    )
    let counted = case entry {
      Seeded(..) -> fn(tables, unit, quest, index, objective) {
        creature_set_support.counted(
          tables:,
          unit:,
          quest:,
          index:,
          objective:,
          scripts:,
        )
      }
      Talked(..) -> creature_set_support.talk_counted
    }
    let value = creature_set.value_of(sets:, creature2_id: creature)
    assert value != 0 as "the creature carries a set"
    assert set.contains(stored, creature)
      as "the world database or a migration stores a spawn of the creature"
    let unit = creature_set_support.unit_of(tables:, creature:, set_id: value)
    let objectives = objectives_of(tables:, quest:)
    let counting =
      list.filter(objectives, fn(pair) {
        counted(tables, unit, quest, pair.0, pair.1)
      })
      |> list.map(fn(pair) { { pair.1 }.objective_id })
    assert counting == [own]
      as "a kill of the creature, or a talk to it, counts for its own objective and for no other of its quest"
    let assert Ok(objective) =
      list.find(objectives, fn(pair) { { pair.1 }.objective_id == own })
      as "the quest holds the objective"
    let groups =
      [{ objective.1 }.reward_pane, ..data_groups({ objective.1 }.kind)]
      |> list.filter(fn(group) { group != 0 })
    assert list.any(groups, fn(group) {
      list.contains(target_group.set_words_of(tables:, group:), value)
    })
      as "the set value is a word of a type 9 group the objective reaches"
  })
}

/// One place a client row reads a TargetGroup: its table, row id, column and the group.
type Reach {
  Reach(table: String, id: Int, column: String, group: Int)
}

/// The columns of the client's schemas that name a TargetGroup's id: file, table and
/// column.
fn schema_consumers() -> List(#(String, String, String)) {
  let known =
    list.filter_map(table.entries(), fn(entry) {
      let name = table_store.schema(entry).table
      use snake <- result.map(naming.module_name(name))
      reference.Table(snake:, type_name: name)
    })
    |> reference.index
  list.flat_map(table.entries(), fn(entry) {
    let schema = table_store.schema(entry)
    schema.columns
    |> list.index_map(fn(column, position) { #(column, position) })
    |> list.filter_map(fn(pair) {
      let #(column, position) = pair
      use <- bool.guard(
        when: position == 0 || column.column_type != tbl_file.Integer32,
        return: Error(Nil),
      )
      use snake <- result.try(
        naming.field_name(column.name) |> result.replace_error(Nil),
      )
      use target <- result.try(reference.referenced_table(
        column: snake,
        tables: known,
      ))
      case target.type_name == "TargetGroup" {
        True -> Ok(#(schema.file, schema.table, column.name))
        False -> Error(Nil)
      }
    })
  })
}

/// The rows of a client table, read from its file: each row's cells by column name.
fn rows_of(file file: String) -> List(List(table_rows.Cell)) {
  let assert Ok(read) =
    table_rows.read(bytes: client_tables.read(file), table: file)
    as "the client's table reads"
  list.map(read.rows, table_rows.cells)
}

fn number(cells cells: List(table_rows.Cell), column column: String) -> Int {
  let assert Ok(table_rows.Cell(value: table_rows.Integer32(number), ..)) =
    list.find(cells, fn(cell) { cell.column == column })
    as "the row has the column"
  number
}

fn id_of(cells: List(table_rows.Cell)) -> Int {
  let assert [table_rows.Cell(value: table_rows.Integer32(id), ..), ..] = cells
    as "a row starts with its id"
  id
}

/// Every place the client's rows read a non-zero TargetGroup: the named columns, a
/// QuestObjective's data of a group kind and a Prerequisite's value of type 44.
fn reaches() -> List(Reach) {
  let typed =
    list.flat_map(schema_consumers(), fn(consumer) {
      let #(file, table, column) = consumer
      list.map(rows_of(file), fn(cells) {
        Reach(table:, id: id_of(cells), column:, group: number(cells, column))
      })
    })
  let objective_data =
    list.flat_map(rows_of("QuestObjective"), fn(cells) {
      objective_kind.kind_of(
        type_number: number(cells, "type"),
        data: number(cells, "data"),
      )
      |> data_groups
      |> list.map(fn(group) {
        Reach(table: "QuestObjective", id: id_of(cells), column: "data", group:)
      })
    })
  let prerequisites =
    list.flat_map(rows_of("Prerequisite"), fn(cells) {
      list.filter_map(["0", "1", "2"], fn(slot) {
        case number(cells, "prerequisiteTypeId" <> slot) {
          44 ->
            Ok(Reach(
              table: "Prerequisite",
              id: id_of(cells),
              column: "value" <> slot,
              group: number(cells, "value" <> slot),
            ))
          _ -> Error(Nil)
        }
      })
    })
  list.flatten([typed, objective_data, prerequisites])
  |> list.filter(fn(reach) { reach.group != 0 })
}

pub fn a_seeded_creature_is_in_no_type_9_group_a_consumer_reads_but_its_own_test() -> Nil {
  // deadline: the client's whole tables and every consumer's file are read once
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let rows = creature_set_support.migrated_rows()
  let sets = creature_set.taken_of(rows:, tables:)
  assert list.sort(schema_consumers(), by: compare_consumers)
    == list.sort(named_consumers, by: compare_consumers)
    as "the columns the client's schemas name a TargetGroup in are the ones the test reads"
  let owners_of =
    list.fold(seeded, dict.new(), fn(owners, entry) {
      let value = creature_set.value_of(sets:, creature2_id: entry.creature)
      dict.upsert(owners, value, fn(held) {
        list.unique([entry.objective, ..option.unwrap(held, or: [])])
      })
    })
  let seeded_values = set.from_list(dict.keys(owners_of))
  assert dict.size(owners_of) == 10
    as "the twelve objectives share ten set values: 7911 that of 7898, and 14538 that of 14171"
  let words_of = fn(group) {
    set.from_list(target_group.set_words_of(tables:, group:))
  }
  let reached =
    list.filter_map(reaches(), fn(reach) {
      case set.to_list(set.intersection(words_of(reach.group), seeded_values)) {
        [] -> Error(Nil)
        values -> Ok(#(reach, values))
      }
    })
  list.each(seeded, fn(entry) {
    assert list.any(reached, fn(found) {
      { found.0 }.table == "QuestObjective" && { found.0 }.id == entry.objective
    })
      as "the scan finds each seeded objective's own group"
  })
  let others =
    list.filter(reached, fn(found) {
      let #(reach, values) = found
      !{
        reach.table == "QuestObjective"
        && list.all(values, fn(value) {
          dict.get(owners_of, value)
          |> result.unwrap(or: [])
          |> list.contains(reach.id)
        })
      }
    })
  assert list.map(others, fn(found) {
      let #(reach, _) = found
      #(reach.table, reach.id, reach.column)
    })
    == []
    as "no group a client row reads holds a seeded creature's set but the objectives' own"
  let assert Ok(pane) =
    list.find(objectives_of(tables:, quest: 5348), fn(pair) {
      { pair.1 }.objective_id == 7911
    })
    as "quest 5348 holds QuestObjective 7911"
  list.each([23_301, 23_302], fn(creature) {
    let unit =
      creature_set_support.unit_of(
        tables:,
        creature:,
        set_id: creature_set.value_of(sets:, creature2_id: creature),
      )
    let counts = fn(scripts) {
      creature_set_support.counted(
        tables:,
        unit:,
        quest: 5348,
        index: pane.0,
        objective: pane.1,
        scripts:,
      )
    }
    assert !counts(objective.no_rows())
      as "the type of 7911 counts no kill of itself"
    assert counts(counted_panes(
      tables:,
      standing: set.from_list([creature]),
      sets:,
    ))
      as "a kill of a Toxic creature counts for 7911 when its goal is a counted one"
  })
}

/// The goals that name a set of which no creature is known, as `objective`'s gap of short
/// checklists names them.
const without_a_member = [6218, 6298]

/// The type 14 and 18 QuestObjectives whose group reaches a creature set, each with its group.
fn goals_by_set(tables tables: table_store.Tables) -> List(#(Int, Int)) {
  list.filter_map(rows_of("QuestObjective"), fn(cells) {
    let type_number = number(cells, "type")
    let group = number(cells, "data")
    case
      { type_number == 14 || type_number == 18 }
      && target_group.set_words_of(tables:, group:) != []
    {
      True -> Ok(#(id_of(cells), group))
      False -> Error(Nil)
    }
  })
}

pub fn every_talk_or_use_goal_that_names_a_set_has_a_member_or_is_named_in_the_gap_test() -> Nil {
  // deadline: the client's whole tables and a migrated database are read once
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let rows = creature_set_support.migrated_rows()
  let sets = creature_set.taken_of(rows:, tables:)
  let members =
    list.map(dict.keys(sets.by_creature), fn(creature) {
      creature_set_support.unit_of(
        tables:,
        creature:,
        set_id: creature_set.value_of(sets:, creature2_id: creature),
      )
    })
  let goals = goals_by_set(tables:)
  let memberless =
    list.filter_map(goals, fn(goal) {
      let #(objective_id, group) = goal
      let tree = target_group.load(group:, rows: target_group.rows_of(tables:))
      case list.any(members, target_group.holds(tree, _)) {
        True -> Error(Nil)
        False -> Ok(objective_id)
      }
    })
    |> list.sort(int.compare)
  assert memberless == without_a_member
    as "every other talk or use goal by set has a member in the creature_set table"
  assert list.all(without_a_member, list.contains(
    objective.short_checklist_objectives,
    _,
  ))
    as "the ones with no member are named in the gap of short checklists"
  assert list.all([8895, 11_515, 11_516], fn(objective_id) {
    list.any(goals, fn(goal) { goal.0 == objective_id })
  })
    as "the walk reads the three talk goals by set"
}

fn compare_consumers(
  a: #(String, String, String),
  b: #(String, String, String),
) -> order.Order {
  string.compare(a.0 <> "/" <> a.2, b.0 <> "/" <> b.2)
}
