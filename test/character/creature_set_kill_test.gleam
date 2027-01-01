//// What the character's rule does with the kill of a creature the creature_set table gives
//// a set (`genesis_prime/shared/creature/killed_unit`, `objective.counts`).
//// Expected values come from these places.
//// - `TargetGroupContainsUnit` (`0x1403b4a20`, case 9) tests a unit's value against each
////   non-zero word of the group, and `QuestObjectiveCountsUnit` (`0x140550c50`) counts a
////   unit of a type 8 objective's group (`TargetGroup.type.9`, `QuestObjective.type.8`).
//// - A kill objective of a count above 1 with flag 0x200 clear stores its progress in
////   thousandths of completion (`0x1406113b0`), so one kill of the four is 250.
//// - Quest2 4536 holds QuestObjective 6176 (type 8, TargetGroup 1584, count 4) and 6178
////   (type 2, Creature2 16630, count 1); TargetGroup 1584 is type 9 with the words 16040,
////   16041 and 16042. Creature2 16632 is the Yeti Frostclaw of the quest's text (client
////   text 151559, Jabbithole quest 4536, retail record); the set the table gives it is the
////   server's pick among the group's words, a guess. Creature2 16631 has no row.
//// - Quest2 5348 holds QuestObjective 7911 alone (type 32, a virtual item, count 10), whose
////   reward pane TargetGroup 6209 is type 9 with the words 22680 and 22681; Creature2 23301
////   and 23302 carry 22680. The client counts no virtual item, so the server's 0x361 carries
////   the count (`QuestObjective.type.32.count_source`), and 0x35c state 2 is Achieved.

import character/character_loot_support as loot
import genesis_prime/character/character_settings.{QuestRules, Rules}
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/virtual_pane
import genesis_prime/shared/creature/creature_set
import gleam/int
import gleam/list
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/creature_set_support
import support/message_support
import support/quest_support
import tools/owned_test

const quest = 4536

pub fn a_kill_of_a_creature_with_a_set_row_advances_its_type_9_objective_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let sets =
    creature_set.taken_of(rows: creature_set_support.migrated_rows(), tables:)
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 3, quests: [
      quest_support.accepted(quest_id: quest, progress: [0, 0]),
    ])
  let rules =
    Rules(..rules, quests: QuestRules(..rules.quests, creature_sets: sets))
  let killed = fn(creature) {
    let #(_, outs) =
      driver.steps(state: entered.character, rules:, messages: [
        driver.a_kill_of(creature:, from: entered.unit.address),
      ])
    loot.quest_frames(outs:)
  }
  assert killed(16_632)
    == [message_support.quest_progress_frame(quest:, index: 0, progress: 250)]
    as "a kill of the creature the table gives set 16040 counts for objective 6176 (one of four, 250 thousandths), whose type 9 group 1584 holds 16040"
  assert killed(16_631) == []
    as "a kill of a creature with no set row counts for no objective of the quest"
  let without_rows =
    Rules(
      ..rules,
      quests: QuestRules(..rules.quests, creature_sets: creature_set.none()),
    )
  let #(_, outs) =
    driver.steps(state: entered.character, rules: without_rows, messages: [
      driver.a_kill_of(creature: 16_632, from: entered.unit.address),
    ])
  assert loot.quest_frames(outs:) == []
    as "with no set rows the same kill counts nothing: the set is what the rule reads"
}

const counts_to_ten = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]

pub fn ten_kills_of_a_pane_sets_members_achieve_the_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let sets =
    creature_set.taken_of(rows: creature_set_support.migrated_rows(), tables:)
  let panes =
    virtual_pane.objectives(slots: virtual_pane.counted(
      tables:,
      standing: set.from_list([23_301, 23_302]),
      sets:,
      touched: set.new(),
    ))
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 23, quests: [
      quest_support.accepted(quest_id: 5348, progress: [0]),
    ])
  let rules =
    Rules(
      ..rules,
      quests: QuestRules(
        ..rules.quests,
        creature_sets: sets,
        script_rows: objective.ScriptRows(
          ..objective.no_rows(),
          virtual_panes: panes,
        ),
      ),
    )
  let #(_, outs) =
    list.fold(counts_to_ten, #(entered.character, []), fn(so_far, number) {
      let creature = case int.is_even(number) {
        True -> 23_302
        False -> 23_301
      }
      let #(state, told) =
        driver.steps(state: so_far.0, rules:, messages: [
          driver.a_kill_of(creature:, from: entered.unit.address),
        ])
      #(state, list.append(so_far.1, told))
    })
  assert loot.quest_frames(outs:)
    == list.map(counts_to_ten, fn(progress) {
      message_support.quest_progress_frame(quest: 5348, index: 0, progress:)
    })
    as "each kill of a member of the pane's set counts one of ten"
  assert list.contains(
    list.map(loot.written(outs:), fn(frame) { #(frame.message_id, frame.body) }),
    message_support.quest_state_frame(quest: 5348, state: 2),
  )
    as "the tenth kill achieves the quest"
}
