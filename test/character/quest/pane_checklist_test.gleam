//// A checklist goal counts a unit of its reward pane whose own condition names that goal
//// (`genesis_prime/character/quest/objective`, `data/world/pane_checklist`). Expected values
//// come from these places.
////
//// - `0x140550c50.reward_pane`: the client counts a unit of an objective's reward pane for it.
//// - `0x1406113b0`: progress is the number of set bits of the objective's mask, one bit for
////   each unit's checklist index.
//// - QuestObjective 13965 (Quest2 7682, objective 1) and 14622 (Quest2 8096, objective 1):
////   type 14, count 6, TargetGroup 4685 (Creature2 37853 alone), reward panes 7461 and 7753.
////   Objective 0 of each quest is done first (the goals open in order).
//// - Prerequisite 14763 and 20740, the priority condition of the circuits of each ship, are
////   type 94 on objective 1 of their quest; 15687 and 20783, that of the False circuits, on
////   objective 3.
//// - Creature2 51030, a sample tube, names the refrigerator goal (QuestObjective 16140,
////   Quest2 8025 objective 1) in its visibility prerequisite 20957 alone.

import genesis_prime/character/quest/objective.{Advanced, SendProgress}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/pane_checklist
import genesis_prime/data/world/target_group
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

const dominion_quest = 7682

const exile_quest = 8096

/// The index of the circuits' objective in each quest.
const circuits_slot = 1

/// The unit of a creature as the client's group test reads it.
fn unit_of(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> target_group.Unit {
  let assert Ok(row) = creature2.get(tables, Creature2Id(creature))
    as "the fixture holds the creature's row"
  target_group.Unit(
    creature_id: Creature2Id(creature),
    faction_id: Faction2Id(row.faction_id),
    unit_race_id: creature2.unit_race_id(row),
    set_id: 0,
  )
}

/// The log of the quest accepted with its first objective done and nothing else counted.
fn accepted_log(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> quest_log.QuestLog {
  quest_support.log_of_on(tables:, rows: [
    quest_support.active(
      quest_id:,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask: 1,
      progress: [1, 0, 0, 0],
    ),
  ])
}

/// A press of the creature's unit, whose checklist index is `index`.
fn press(
  tables tables: table_store.Tables,
  log log: quest_log.QuestLog,
  creature creature: Int,
  index index: Int,
) -> objective.Advanced {
  objective.advance(
    reused: set.new(),
    log:,
    tables:,
    event: Used(
      target: unit_of(tables:, creature:),
      checklist_index: index,
      unit: quest_support.unit_ref(unit_id: index + 1),
      by_item: False,
    ),
    now_ms: 0,
    scripts: objective.no_rows(),
  )
}

/// The count the client shows for the quest's circuits goal.
fn shown(
  tables tables: table_store.Tables,
  log log: quest_log.QuestLog,
  quest_id quest_id: Int,
) -> Int {
  let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
    as "the fixture holds the quest"
  quest_view.objective_progress(
    view: quest_log.view(log:),
    quest:,
    index: circuits_slot,
  )
}

/// The count the client shows after one press of the creature on a fresh log.
fn counted_by_a_press(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  creature creature: Int,
) -> Int {
  let log = accepted_log(tables:, quest_id:)
  shown(tables:, log: press(tables:, log:, creature:, index: 2).log, quest_id:)
}

pub fn a_checklist_goal_counts_a_unit_of_its_reward_pane_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let log = accepted_log(tables:, quest_id: dominion_quest)

  let pressed = press(tables:, log:, creature: 39_974, index: 2)

  assert list.contains(
    pressed.effects,
    SendProgress(
      quest_id: dominion_quest,
      objective_index: circuits_slot,
      progress: 4,
    ),
  )
    as "a circuit of pane 7461 sets its bit"
  assert shown(tables:, log: pressed.log, quest_id: dominion_quest) == 1

  [
    #(dominion_quest, [39_975, 39_976, 39_977, 39_978]),
    #(exile_quest, [50_601, 50_603, 50_604, 50_605, 50_606, 50_607]),
  ]
  |> list.each(fn(ship) {
    use creature <- list.each(ship.1)
    assert counted_by_a_press(tables:, quest_id: ship.0, creature:) == 1
      as "each circuit of a ship counts for that ship's quest"
  })
}

pub fn a_unit_in_neither_the_group_nor_the_pane_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()

  assert counted_by_a_press(tables:, quest_id: dominion_quest, creature: 39_974)
    == 1
    as "the scene counts a circuit of the pane"
  assert counted_by_a_press(tables:, quest_id: dominion_quest, creature: 38_120)
    == 0
    as "Creature2 38120 is in neither TargetGroup 4685 nor pane 7461"
  assert counted_by_a_press(tables:, quest_id: dominion_quest, creature: 50_601)
    == 0
    as "the other ship's circuit is in neither"
}

pub fn a_false_circuit_counts_nothing_for_the_circuits_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()

  [#(dominion_quest, 39_974, 39_985), #(exile_quest, 50_603, 50_695)]
  |> list.each(fn(ship) {
    let #(quest_id, circuit, false_circuit) = ship
    assert counted_by_a_press(tables:, quest_id:, creature: circuit) == 1
      as "a true circuit counts"
    assert counted_by_a_press(tables:, quest_id:, creature: false_circuit) == 0
      as "a False circuit of the same pane names objective 3, not 1"
  })
}

pub fn a_circuit_pressed_twice_counts_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let log = accepted_log(tables:, quest_id: dominion_quest)

  let first = press(tables:, log:, creature: 39_975, index: 3)
  let again = press(tables:, log: first.log, creature: 39_975, index: 3)

  assert shown(tables:, log: first.log, quest_id: dominion_quest) == 1
    as "the first press counts"
  assert again == Advanced(log: first.log, effects: [])
    as "its bit is set, so the second press counts nothing"
}

/// No client row holds a unit both in a goal's pane and named for that goal by its
/// visibility prerequisite alone, so the refrigerator goal, which has no pane, is given the
/// one that holds the sample tube (5384).
pub fn a_condition_on_being_seen_does_not_make_a_pane_unit_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(
    table: "QuestObjective",
    id: 16_140,
    with: [#("targetGroupIdRewardPane", Integer(5384))],
  )
  let named = fn(creature) {
    let assert Ok(row) = creature2.get(tables, Creature2Id(creature))
      as "the fixture holds the creature's row"
    pane_checklist.names(tables:, row:)
  }

  assert named(39_974) == [#(dominion_quest, circuits_slot)]
    as "a circuit's priority prerequisite names the goal"
  assert named(51_030) == []
    as "the tube names it in its visibility prerequisite alone"
  assert pane_checklist.added(tables:, objective_id: 16_140) == []
    as "so the tube of the pane is not added to the goal"
}
