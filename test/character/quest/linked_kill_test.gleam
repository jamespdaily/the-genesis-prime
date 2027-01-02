//// Which virtual-item goals a kill of a creature that links them counts
//// (`genesis_prime/character/quest/objective`, `linked_kill_counts`), a server rule, as the
//// client counts no virtual item. Expected values come from these places.
//// - Quest2 7388: QuestObjective 13607, type 32, count 30. Creature2 36061, 36067 and 37277
////   "Scorchbloom" (activate spell 448) and 35987, 62094 and 62111, the Fangstems (no
////   activate spell), name it in `questAnimStateId`. The quest's text names both kinds.
//// - One Fire Flower for each Fangstem is a guess: no client row or retail record gives one.
//// - Over the client's tables, every other creature with no activate spell that links a
////   type 32 goal has Creature2 flags bit 0, which keeps a player from targeting it: among
////   them Creature2 37512 "Rock" (quest 5134, whose goal is to open a strongbox), of
////   CreationTypeEnum 0.
//// - Spell4Effects row 578 (of Spell4 448) is given effect type 42, quest 7388 and index 0
////   for the one case no client row holds: a linked goal a spell effect advances.

import genesis_prime/character/quest/objective.{type Advanced, SendProgress}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{Creature2DifficultyId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/objective_event.{Killed}
import genesis_prime/shared/quest/objective_link
import gleam/list
import gleam/set
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test
import unitest

const quest = 7388

const fangstems = [35_987, 62_094, 62_111]

const blooms = [36_061, 36_067, 37_277]

pub fn the_goals_a_linked_kill_counts_are_these_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let counted = {
    use quest <- list.flat_map(quest_log.quests(tables:))
    list.index_map(quest.objectives, fn(goal, index) {
      let creatures =
        objective_link.creatures_linked(tables:, quest_id: quest.id, index:)
        |> list.filter(fn(creature_id) {
          objective.linked_kill_counts(
            tables:,
            quest_id: quest.id,
            index:,
            objective: goal,
            creature_id:,
          )
        })
        |> list.map(fn(creature) { creature.value })
      #(goal.objective_id, creatures)
    })
    |> list.filter(fn(found) { found.1 != [] })
  }
  assert counted == [#(13_607, fangstems)]
    as "the Fire Flowers of quest 7388 alone, by its three Fangstems"
}

/// A kill of the creature with quest 7388 open and nothing counted.
fn slain(tables: table_store.Tables, creature: Int) -> Advanced {
  objective.advance(
    log: quest_support.logged(tables:, quest_id: quest, done: []),
    tables:,
    event: Killed(
      target: quest_support.unit_of(creature:),
      checklist_index: -1,
      difficulty: Creature2DifficultyId(0),
      hostile: True,
    ),
    reused: set.new(),
    scripts: objective.no_rows(),
    now_ms: 0,
  )
}

pub fn a_kill_of_a_linked_creature_with_no_activate_spell_counts_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(fangstems, fn(creature) {
    assert slain(tables, creature).effects
      == [SendProgress(quest_id: quest, objective_index: 0, progress: 1)]
      as "a Fangstem's death gives one Fire Flower"
  })
}

pub fn a_kill_of_a_linked_creature_that_is_pressed_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(blooms, fn(creature) {
    assert slain(tables, creature).effects == []
      as "a Scorchbloom is counted by its press"
  })
}

pub fn a_linked_goal_a_spell_effect_advances_takes_no_kill_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.added(
    "Spell4Effects",
    copy_of: 578,
    id: 999_999_578,
    with: [
      #("effectType", Integer(42)),
      #("dataBits00", Integer(quest)),
      #("dataBits01", Integer(0)),
      #("dataBits02", Integer(1)),
    ],
  )
  list.each(fangstems, fn(creature) {
    assert slain(tables, creature).effects == []
      as "the cast counts the goal, so a kill would count it twice"
  })
}
