//// What the character's rule does with the kill of a creature the creature_set table gives
//// a set (`genesis_prime/character/character_rule` `killed_unit`, `objective.counts`).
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

import character/character_loot_support as loot
import genesis_prime/character/character_rule.{QuestRules, Rules}
import genesis_prime/shared/creature/creature_set
import gleam/list
import support/character_rule_driver_support as driver
import support/character_tables
import support/creature_set_support
import support/message_support
import support/quest_support
import tools/owned_test

const quest = 4536

/// The frames of the objectives' progress and the quest's state the outs write.
fn quest_frames(outs outs: List(character_rule.Out)) -> List(#(Int, BitArray)) {
  loot.written(outs:)
  |> list.filter(fn(frame) { frame.message_id == 0x0361 })
  |> list.map(fn(frame) { #(frame.message_id, frame.body) })
}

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
    quest_frames(outs:)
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
  assert quest_frames(outs:) == []
    as "with no set rows the same kill counts nothing: the set is what the rule reads"
}
