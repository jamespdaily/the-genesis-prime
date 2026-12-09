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
//// - `QuestObjective.type.10`, `QuestObjectiveCountsUnit` (`0x140550c50`): a type 10 objective
////   whose data is not 0 is a checklist the client offers an interact for; the world event
////   the server counts for it is the server's own guess (a use or a kill of a unit of the
////   data's TargetGroup, one bit for each spawn).
////
//// The client's rows in the fixture:
//// - quest 3487: objective 0 is 4489 (type 10, data 1322, count 4). The fixture holds no
////   TargetGroup 1322, so the tests add it as the client's row has it: a type 1 group of the
////   one creature Creature2 11251.
//// - quest 10520: objective 0 is 21294 (type 14, TargetGroup 14425, count 3); 14425 is
////   a type 1 group of Creature2 73500. Creature 73464 is in no group of a checklist.
//// - quest 5261: objective 7647 (type 28, PathSoldierActivate 37, count 4); row 37 is
////   mode 1 and names Creature2 35249.

import genesis_prime/character/quest/objective.{
  Advanced, ReleaseUnit, SendProgress,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2DifficultyId, Creature2Id, Faction2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/shared/quest/objective_event.{Killed, Used}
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

const cannon_quest = 3487

const cannon = 11_251

const cannon_group = 1322

const cannon_objective = 4489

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
  quest_support.progress_of(log:, quest_id:)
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

/// Runs the body on the fixture's tables with TargetGroup 1322 added as the client's row has
/// it (a type 1 group of Creature2 11251) and with these cells of QuestObjective 4489 changed
/// (the column and its new value).
fn with_cannon_group(
  edits edits: List(#(String, Int)),
  body body: fn(table_store.Tables) -> a,
) -> a {
  quest_support.with_group(
    group: cannon_group,
    creature: cannon,
    edits: list.map(edits, fn(edit) { #(cannon_objective, edit.0, edit.1) }),
    body:,
  )
}

/// The log of quest 3487 accepted with this stored progress for objective 0 (the mask).
fn cannon_log(mask mask: Int) -> quest_log.QuestLog {
  quest_support.log_of(rows: [
    quest_support.accepted(quest_id: cannon_quest, progress: [mask, 0, 0]),
  ])
}

fn killed(
  tables tables: table_store.Tables,
  creature creature: Int,
  index index: Int,
) -> objective_event.Event {
  Killed(
    target: unit_of(tables:, creature:),
    checklist_index: index,
    difficulty: Creature2DifficultyId(0),
    hostile: True,
  )
}

fn advanced(
  tables tables: table_store.Tables,
  log log: quest_log.QuestLog,
  event event: objective_event.Event,
) -> objective.Advanced {
  objective.advance(
    reused: set.new(),
    log:,
    tables:,
    event:,
    now_ms: 0,
    scripts: objective.no_rows(),
  )
}

pub fn a_use_of_a_unit_of_the_group_sets_its_bit_and_four_bits_finish_objective_4489_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_cannon_group([])
  let assert Ok(quest) = quest_row.quest_of(tables:, id: cannon_quest)
    as "the fixture holds the quest"
  let step = fn(log: quest_log.QuestLog, index: Int, mask: Int) {
    let counted =
      advanced(tables:, log:, event: used(tables:, creature: cannon, index:))
    assert counted.effects
      == [
        SendProgress(quest_id: cannon_quest, objective_index: 0, progress: mask),
        ReleaseUnit(unit_id: index),
      ]
      as "a use of a unit of TargetGroup 1322 sets the bit of its index; 0x361 carries the whole mask (0x140611680)"
    assert stored(log: counted.log, quest_id: cannon_quest) == [mask, 0, 0]
      as "the stored progress of objective 0 is the mask"
    counted.log
  }
  let one = step(cannon_log(mask: 0), 0, 1)
  let two = step(one, 1, 3)
  let three = step(two, 2, 7)
  assert !quest_view.objective_done(
    view: quest_log.view(log: three),
    quest:,
    index: 0,
  )
    as "three bits of a count of 4 leave the objective open (0x1406115a0)"
  assert shown(log: three, tables:, quest_id: cannon_quest) == 3
    as "the client shows the three bits set (0x1406113b0)"
  let four = step(three, 3, 15)
  assert quest_view.objective_done(
    view: quest_log.view(log: four),
    quest:,
    index: 0,
  )
    as "the fourth bit reaches the count of 4 (0x1406115a0)"
  assert shown(log: four, tables:, quest_id: cannon_quest) == 4
}

pub fn a_kill_of_a_unit_of_the_group_sets_the_bit_of_its_index_and_a_use_and_a_kill_of_one_unit_count_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_cannon_group([])
  let killed_at = fn(index) { killed(tables:, creature: cannon, index:) }
  let used_at = fn(index) { used(tables:, creature: cannon, index:) }
  let kill = advanced(tables:, log: cannon_log(mask: 0), event: killed_at(2))
  assert kill.effects
    == [SendProgress(quest_id: cannon_quest, objective_index: 0, progress: 4)]
    as "a kill of a unit of the group sets the bit of the index the kill carries, and releases no unit (marked guess)"
  assert stored(log: kill.log, quest_id: cannon_quest) == [4, 0, 0]
  assert shown(log: kill.log, tables:, quest_id: cannon_quest) == 1
  assert advanced(tables:, log: kill.log, event: used_at(2))
    == Advanced(log: kill.log, effects: [])
    as "a use of the unit a kill counted counts nothing: one bit for one unit (marked guess)"
  let used = advanced(tables:, log: kill.log, event: used_at(1))
  assert advanced(tables:, log: used.log, event: killed_at(1))
    == Advanced(log: used.log, effects: [])
    as "a kill of the unit a use counted counts nothing"
  assert advanced(tables:, log: used.log, event: killed_at(2))
    == Advanced(log: used.log, effects: [])
    as "nor does a second kill at a set bit"
  let both = advanced(tables:, log: used.log, event: killed_at(3))
  assert stored(log: both.log, quest_id: cannon_quest) == [14, 0, 0]
    as "the bits of indexes 1, 2 and 3: a use and a kill of one unit set one bit between them"
}

pub fn a_type_10_group_objective_counts_nothing_for_a_stranger_a_counted_bit_or_an_unplaced_unit_and_the_data_0_and_type_13_rows_count_no_unit_test() -> Nil {
  use <- owned_test.run(120_000)
  let counts_nothing = fn(
    edits: List(#(String, Int)),
    creature: Int,
    index: Int,
    mask: Int,
    row: String,
  ) {
    use tables <- with_cannon_group(edits)
    let log = cannon_log(mask:)
    assert advanced(tables:, log:, event: used(tables:, creature:, index:))
      == Advanced(log:, effects: [])
      as { row <> ", by a use" }
    assert advanced(tables:, log:, event: killed(tables:, creature:, index:))
      == Advanced(log:, effects: [])
      as { row <> ", by a kill" }
  }
  let control = {
    use tables <- with_cannon_group([])
    let log = cannon_log(mask: 0)
    let by_use =
      advanced(tables:, log:, event: used(tables:, creature: cannon, index: 0))
    let by_kill =
      advanced(
        tables:,
        log:,
        event: killed(tables:, creature: cannon, index: 0),
      )
    #(by_use.effects, by_kill.effects)
  }
  let first =
    SendProgress(quest_id: cannon_quest, objective_index: 0, progress: 1)
  assert control == #([first, ReleaseUnit(unit_id: 0)], [first])
    as "control: the objective as the client has it counts a unit of the group at index 0, by a use and by a kill"
  counts_nothing([], outsider, 1, 0, "a unit outside TargetGroup 1322")
  counts_nothing([], cannon, 2, 4, "a unit whose bit is set")
  counts_nothing([], cannon, -1, 0, "a unit with no place in the picture")
  counts_nothing([#("data", 0)], cannon, 0, 0, "a type 10 row with data 0")
  counts_nothing(
    [#("data", 18_876)],
    cannon,
    0,
    0,
    "a type 10 row whose data names no TargetGroup row",
  )
  counts_nothing([#("type", 13)], cannon, 0, 0, "a type 13 row")
}

pub fn a_kill_of_a_unit_whose_bit_is_set_is_counted_already_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_cannon_group([])
  let quest = quest_view.quest_of(tables:, quest_id: cannon_quest)
  let view = quest_log.view(log: cannon_log(mask: 4))
  let counted_already = fn(index) {
    objective.counted_already(
      view:,
      quest:,
      index: 0,
      event: killed(tables:, creature: cannon, index:),
    )
  }
  assert counted_already(2)
    as "bit 2 is set in objective 0's mask: a kill at index 2 is counted already"
  assert !counted_already(1) as "bit 1 is clear: a kill at index 1 is not"
}
