//// The type 46 ("kill a unit of this rank or higher") objectives and the Creature2 rows of the
//// client's tables, settled with the rule's reading of a kill
//// (`genesis_prime/character/quest/objective`). Expected values come from these places.
//// - `GetUnitDifficulty` (`0x14045ba40`): a unit with a creature has the id of its Creature2
////   row as its difficulty (SetUnitCreature, `0x140458a75`, copies it to the unit's field at
////   +0x30, and the function reads it there or from the creature at +0x14); only a unit with
////   no creature reads as 25. Gap: the other writers of the unit's +0x30 field were not
////   searched, and the largest id any row holds today is 24, so a larger one in a later table
////   makes that gap matter.
//// - `QuestObjectiveCountsUnit` (`0x140550c50`, case 0x2e, `QuestObjective.type.46`): a
////   Hostile unit whose difficulty id is at least the objective's data counts.
//// - QuestObjective 18972 is the one type 46 row (measured with `table_rows QuestObjective
////   type=46`): quest 9940 "Prime Executioner", data 6, count 20, flags 1536, no reward pane,
////   its text 673895. Creature2Difficulty 6 has the title text 239901, "Rank: Prime" (client
////   text file). Creature2 23428 has difficulty 6 and Creature2 9611 has difficulty 5.

import genesis_prime/character/quest/objective.{SendProgress}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/id.{
  Creature2DifficultyId, Creature2Id, LocalizedTextId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_row
import gleam/list
import gleam/set
import support/client_tables
import support/quest_support
import tools/owned_test
import unitest

/// The largest difficulty id a Creature2 row holds today; a larger one in a later table sends
/// the reader back to the +0x30 gap named in the module doc.
const largest_read_as_the_rows = 24

pub fn every_creature_row_has_a_difficulty_id_the_client_reads_as_its_own_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let above =
    creature2.all(tables)
    |> list.filter(fn(row) {
      row.creature2_difficulty_id > largest_read_as_the_rows
    })
    |> list.map(fn(row) { #(row.id, row.creature2_difficulty_id) })
  assert above == []
    as "no Creature2 row holds a difficulty id above 24, the largest the +0x30 gap was weighed against (see the module doc); these (creature, id) pairs do"
}

/// A kill of the Creature2 `creature` by a player Hostile to it, as the objective rule takes
/// it: the creature's difficulty is the id of its row.
fn hostile_kill(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> objective_event.Event {
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature))
    as "the tables hold the killed creature"
  objective_event.Killed(
    target: quest_support.unit_of(creature:),
    checklist_index: -1,
    difficulty: creature2.creature2_difficulty_id(row),
    hostile: True,
  )
}

/// The objective rule's answer to the kill, for the log.
fn killed(
  tables tables: table_store.Tables,
  log log: quest_log.QuestLog,
  creature creature: Int,
) -> objective.Advanced {
  objective.advance(
    reused: set.new(),
    log:,
    tables:,
    event: hostile_kill(tables:, creature:),
    now_ms: 0,
    scripts: objective.no_rows(),
  )
}

pub fn quest_9940_counts_a_prime_kill_and_not_a_lower_rank_kill_through_the_real_tables_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let rows =
    quest_objective.all(tables)
    |> list.filter(fn(row) { row.type_ == 46 })
  let assert [row] = rows
    as "the tables hold one type 46 objective row, QuestObjective 18972"
  assert row.id == 18_972
  assert #(row.data, row.count, row.flags, row.target_group_id_reward_pane)
    == #(6, 20, 1536, 0)
    as "the row is data 6, count 20, flags 1536 (raw count) and no reward pane, the columns the rule tests edit in"
  assert quest_objective.localized_text_id_full(row) == LocalizedTextId(673_895)
    as "the objective's text is 673895"
  let assert Ok(rank) =
    creature2_difficulty.get(tables:, id: Creature2DifficultyId(row.data))
    as "the rank the objective names is a Creature2Difficulty row"
  assert creature2_difficulty.localized_text_id_title(rank)
    == LocalizedTextId(239_901)
    as "Creature2Difficulty 6 is titled by text 239901, \"Rank: Prime\""

  // The quest the row is a slot of.
  let slots =
    list.flat_map(quest2.all(tables), fn(quest) {
      quest_row.objective_ids(quest:)
      |> list.index_map(fn(objective_id, index) {
        #(quest.id, index, objective_id)
      })
    })
    |> list.filter(fn(slot) { slot.2 == row.id })
  let assert [#(quest_id, index, _)] = slots
    as "one slot of one quest holds QuestObjective 18972"
  assert quest_id == 9940

  let log = quest_support.logged(tables:, quest_id:, done: [])
  let counted = killed(tables:, log:, creature: 23_428)
  assert counted.effects
    == [SendProgress(quest_id:, objective_index: index, progress: 1)]
    as "a hostile kill of Creature2 23428 (difficulty 6, the row's data) takes the objective from 0 to 1 of 20"
  assert killed(tables:, log: counted.log, creature: 23_428).effects
    == [SendProgress(quest_id:, objective_index: index, progress: 2)]
    as "the next such kill takes it to 2"
  assert killed(tables:, log:, creature: 9611).effects == []
    as "a hostile kill of Creature2 9611 (difficulty 5, below the row's data) takes the objective nowhere"
}
