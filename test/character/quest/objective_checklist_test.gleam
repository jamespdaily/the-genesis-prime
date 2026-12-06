//// What an activation of a unit does to a checklist objective (`genesis_prime/character/quest/objective`,
//// types 14 and 28; the talk to a type 18 target is in `interaction_talk_target_test`).
//// Expected values come from these places.
//// - `0x140611680` and `opcode.0x361`: the objective's stored progress is a 32-bit mask
////   with one bit for each unit counted (the unit's checklist index), the client's
////   shown progress is the number of bits set (`0x1406113b0`) and the objective is done
////   once that reaches its count (`0x1406115a0`); the server sends the whole mask.
//// - `QuestObjective.type.14`, `.28`: the data of a type 14 objective is a TargetGroup, and
////   the data of a type 28 one a PathSoldierActivate row whose `creature2Id` is the
////   unit; the objective is a checklist when that row's mode is 1 or 2.
////
//// The client's rows in the fixture:
//// - quest 10520: objective 0 is 21294 (type 14, TargetGroup 14425, count 3); 14425 is
////   a type 1 group of Creature2 73500. Creature 73464 is in no group of a checklist.
//// - quest 5261: objective 7647 (type 28, PathSoldierActivate 37, count 4); row 37 is
////   mode 1 and names Creature2 35249.

import genesis_prime/character/quest/objective.{
  Advanced, ReleaseUnit, SendProgress,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store.{ActiveQuest, ActiveRow}
import genesis_prime/shared/quest/objective_event.{Used}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import gleam/list
import gleam/set
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test

const checklist_quest = 10_520

const checklist_creature = 73_500

const path_quest = 5261

const path_creature = 35_249

const outsider = 73_464

/// The unit of a creature as the client's group test reads it: its Creature2 id, the
/// Faction2 its 0x262 gave it (these tests give 0) and its row's UnitRace.
fn unit_of(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> target_group.Unit {
  let assert Ok(row) = creature2.get(tables, Creature2Id(creature))
    as "the fixture holds the creature's row"
  target_group.Unit(
    creature_id: Creature2Id(creature),
    faction_id: Faction2Id(0),
    unit_race_id: creature2.unit_race_id(row),
    set_id: 0,
  )
}

fn used(
  tables tables: table_store.Tables,
  creature creature: Int,
  index index: Int,
) -> objective_event.Event {
  Used(
    target: unit_of(tables:, creature:),
    checklist_index: index,
    unit: quest_support.unit_ref(unit_id: index),
    by_item: False,
  )
}

/// The log of quest 10520 accepted with nothing counted.
fn fresh_log() -> quest_log.QuestLog {
  quest_support.log_of(rows: [
    quest_support.accepted(quest_id: checklist_quest, progress: [0, 0, 0, 0, 0]),
  ])
}

/// The stored progress of the quest's objectives, as the log is saved.
fn stored(log log: quest_log.QuestLog, quest_id quest_id: Int) -> List(Int) {
  let assert [ActiveRow(active: ActiveQuest(progress:, ..), ..)] =
    quest_log.rows(log:, now_ms: 0)
    |> list.filter(fn(row) { row.quest_id == quest_id })
    as "the quest is in the active list"
  progress
}

/// The progress the client shows for the quest's objective 0 (`0x1406113b0`).
fn shown(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> Int {
  let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
    as "the fixture holds the quest"
  quest_view.objective_progress(
    view: quest_log.view(log: log),
    quest:,
    index: 0,
  )
}

pub fn activating_a_checklist_target_sets_its_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let counted =
    objective.advance(
      reused: set.new(),
      log: fresh_log(),
      tables:,
      event: used(tables:, creature: checklist_creature, index: 2),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  assert counted.effects
    == [
      SendProgress(quest_id: checklist_quest, objective_index: 0, progress: 4),
      ReleaseUnit(unit_id: 2),
    ]
    as "the unit of index 2 sets bit 2, and 0x361 carries the whole mask (opcode.0x361); the unit is then released"
  assert stored(log: counted.log, quest_id: checklist_quest) == [4, 0, 0, 0, 0]
    as "the stored progress of objective 0 is the mask"
  assert shown(log: counted.log, tables:, quest_id: checklist_quest) == 1
    as "the client shows the one bit set (0x1406113b0)"
}

pub fn a_checklist_is_done_when_its_bit_count_reaches_its_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let assert Ok(quest) = quest_row.quest_of(tables:, id: checklist_quest)
    as "the fixture holds the quest"
  let count = fn(log, index) {
    objective.advance(
      reused: set.new(),
      log:,
      tables:,
      event: used(tables:, creature: checklist_creature, index:),
      now_ms: 0,
      scripts: objective.no_rows(),
    ).log
  }

  let two = list.fold([0, 1], fresh_log(), count)
  assert !quest_view.objective_done(
    view: quest_log.view(log: two),
    quest:,
    index: 0,
  )
    as "two bits of a count of 3 leave the objective open"
  assert shown(log: two, tables:, quest_id: checklist_quest) == 2

  let three = count(two, 2)
  assert quest_view.objective_done(
    view: quest_log.view(log: three),
    quest:,
    index: 0,
  )
    as "the third bit reaches the count"
  assert shown(log: three, tables:, quest_id: checklist_quest) == 3
  assert stored(log: three, quest_id: checklist_quest) == [7, 0, 0, 0, 0]

  let apart = list.fold([31, 0, 17], fresh_log(), count)
  assert quest_view.objective_done(
    view: quest_log.view(log: apart),
    quest:,
    index: 0,
  )
    as "any three bits do, bit 31 among them"
  assert stored(log: apart, quest_id: checklist_quest)
    == [0x80020001, 0, 0, 0, 0]
    as "bit 31 is part of the mask"
}

pub fn a_target_already_counted_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let event = used(tables:, creature: checklist_creature, index: 2)
  let first =
    objective.advance(
      reused: set.new(),
      log: fresh_log(),
      tables:,
      event:,
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  let again =
    objective.advance(
      reused: set.new(),
      log: first.log,
      tables:,
      event:,
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  assert again == Advanced(log: first.log, effects: [])
    as "the bit is set already: no second 0x361 and the log is as it was"
  assert stored(log: again.log, quest_id: checklist_quest) == [4, 0, 0, 0, 0]
    as "one bit, not two"
}

pub fn activating_a_path_soldier_target_sets_its_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let log =
    quest_support.log_of(rows: [
      quest_support.accepted(quest_id: path_quest, progress: [0]),
    ])
  let counted =
    objective.advance(
      reused: set.new(),
      log:,
      tables:,
      event: used(tables:, creature: path_creature, index: 1),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  assert counted.effects
    == [
      SendProgress(quest_id: path_quest, objective_index: 0, progress: 2),
      ReleaseUnit(unit_id: 1),
    ]
    as "the unit PathSoldierActivate 37 names sets its bit in a mode 1 objective"
  assert shown(log: counted.log, tables:, quest_id: path_quest) == 1
    as "one bit of a count of 4"
}

/// QuestObjective 7647 as a type 27, the one type the client tests beside 28 for a
/// PathSoldierActivate checklist (`0x1405517a0`). The client's only type 27 row (7192)
/// is in no quest, so the row of quest 5261 is changed to the type.
pub fn activating_a_type_27_path_soldier_target_sets_its_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(table: "QuestObjective", id: 7647, with: [
    #("type", Integer(27)),
  ])
  let log =
    quest_support.log_of(rows: [
      quest_support.accepted(quest_id: path_quest, progress: [0]),
    ])
  let counted =
    objective.advance(
      reused: set.new(),
      log:,
      tables:,
      event: used(tables:, creature: path_creature, index: 1),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  assert counted.effects
    == [
      SendProgress(quest_id: path_quest, objective_index: 0, progress: 2),
      ReleaseUnit(unit_id: 1),
    ]
    as "the unit PathSoldierActivate 37 names sets its bit in a mode 1 objective of type 27 as of type 28 (0x1405517a0)"
  assert shown(log: counted.log, tables:, quest_id: path_quest) == 1
    as "one bit of a count of 4"
}

pub fn a_unit_outside_the_target_group_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let log = fresh_log()
  assert objective.advance(
      reused: set.new(),
      log:,
      tables:,
      event: used(tables:, creature: outsider, index: 1),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
    == Advanced(log:, effects: [])
    as "a unit TargetGroup 14425 does not hold takes no bit"
  assert objective.advance(
      reused: set.new(),
      log:,
      tables:,
      event: used(tables:, creature: checklist_creature, index: 32),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
    == Advanced(log:, effects: [])
    as "an index of 32 or more is never counted (0x140611680)"
}

pub fn a_checklist_target_is_used_while_its_objective_is_open_and_its_bit_clear_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let used_now =
    objective.use_targets(
      view: quest_log.view(log: fresh_log()),
      tables:,
      scripts: objective.no_rows(),
    )
  assert used_now(
    unit_of(tables:, creature: checklist_creature),
    2,
    quest_support.unit_ref(unit_id: 2),
  )
    as "an open type 14 objective whose group holds the unit, bit 2 clear"
  assert !used_now(
    unit_of(tables:, creature: outsider),
    2,
    quest_support.unit_ref(unit_id: 2),
  )
    as "a unit TargetGroup 14425 does not hold counts for no objective"
}

pub fn a_checklist_target_whose_bit_is_set_is_not_used_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let counted =
    objective.advance(
      reused: set.new(),
      log: fresh_log(),
      tables:,
      event: used(tables:, creature: checklist_creature, index: 2),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  let used_now =
    objective.use_targets(
      view: quest_log.view(log: counted.log),
      tables:,
      scripts: objective.no_rows(),
    )
  let unit = unit_of(tables:, creature: checklist_creature)
  assert !used_now(unit, 2, quest_support.unit_ref(unit_id: 2))
    as "bit 2 is set: the client counts the unit never again (0x140611680)"
  assert used_now(unit, 1, quest_support.unit_ref(unit_id: 1))
    as "another unit of the objective, bit 1 clear, still counts"
}

pub fn a_checklist_target_of_a_done_objective_is_not_used_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let count = fn(log, index) {
    objective.advance(
      reused: set.new(),
      log:,
      tables:,
      event: used(tables:, creature: checklist_creature, index:),
      now_ms: 0,
      scripts: objective.no_rows(),
    ).log
  }
  let done = list.fold([0, 1, 2], fresh_log(), count)
  assert !objective.use_targets(
    view: quest_log.view(log: done),
    tables:,
    scripts: objective.no_rows(),
  )(
    unit_of(tables:, creature: checklist_creature),
    3,
    quest_support.unit_ref(unit_id: 3),
  )
    as "the objective's count of 3 is reached, so it is not open and counts nothing"
}

pub fn a_use_that_sets_a_new_type_14_bit_releases_the_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  // The unit goes for everyone when its use sets a bit the objective did not hold, as any
  // used quest object does (the server's choice); a unit whose bit is set counts for nothing
  // (`0x140611680`) and so releases nothing.
  let tables = character_tables.shared()
  let first =
    objective.advance(
      reused: set.new(),
      log: fresh_log(),
      tables:,
      event: used(tables:, creature: checklist_creature, index: 2),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  assert list.last(first.effects) == Ok(ReleaseUnit(unit_id: 2))
    as "the use that sets bit 2 ends with the release of that unit"
  let again =
    objective.advance(
      reused: set.new(),
      log: first.log,
      tables:,
      event: used(tables:, creature: checklist_creature, index: 2),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  assert again == Advanced(log: first.log, effects: [])
    as "the unit whose bit is set counts nothing and releases nothing"
  let other =
    objective.advance(
      reused: set.new(),
      log: first.log,
      tables:,
      event: used(tables:, creature: checklist_creature, index: 1),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  assert list.last(other.effects) == Ok(ReleaseUnit(unit_id: 1))
    as "another unit of the objective, bit 1, is released by its own use"
}

pub fn a_use_that_sets_a_new_type_28_bit_releases_the_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 7647 (quest 5261) is type 28 on PathSoldierActivate 37, a mode 1 row, so
  // it is a checklist (`0x1405517a0`).
  let tables = character_tables.shared()
  let log =
    quest_support.log_of(rows: [
      quest_support.accepted(quest_id: path_quest, progress: [0]),
    ])
  let first =
    objective.advance(
      reused: set.new(),
      log:,
      tables:,
      event: used(tables:, creature: path_creature, index: 1),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
  assert list.last(first.effects) == Ok(ReleaseUnit(unit_id: 1))
    as "the use that sets bit 1 ends with the release of the unit"
  assert objective.advance(
      reused: set.new(),
      log: first.log,
      tables:,
      event: used(tables:, creature: path_creature, index: 1),
      now_ms: 0,
      scripts: objective.no_rows(),
    )
    == Advanced(log: first.log, effects: [])
    as "the unit whose bit is set counts nothing and releases nothing"
}
