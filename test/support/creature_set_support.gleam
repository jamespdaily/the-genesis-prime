//// What the tests of the creature_set table share: the rows a migrated database holds, the
//// unit a kill of a seeded creature is counted for, and whether that kill counts for an
//// objective (`creature_set_test` of `root/content` is the test of the table's load).

import genesis_prime/character/quest/objective
import genesis_prime/data/table/id.{Creature2DifficultyId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/shared/creature/creature_set.{type Row}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_row
import support/content_support
import support/database_support
import support/quest_plan_support

/// Every row of the creature_set table of a migrated database of its own, read by the
/// load's own query.
pub fn migrated_rows() -> List(Row) {
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    content_creature_set.rows(db: content_support.connect(database:))
    as "the query ran"
  rows
}

/// The unit a kill of the creature is counted for: the unit a spawn of it is
/// (`quest_plan_support.unit_of`) with the set value the table gave it.
pub fn unit_of(
  tables tables: table_store.Tables,
  creature creature: Int,
  set_id set_id: Int,
) -> target_group.Unit {
  target_group.Unit(..quest_plan_support.unit_of(tables:, creature:), set_id:)
}

/// Whether a kill of the unit counts for the objective at the index of the quest.
pub fn counted(
  tables tables: table_store.Tables,
  unit unit: target_group.Unit,
  quest quest: Int,
  index index: Int,
  objective row: quest_row.Objective,
  scripts scripts: objective.ScriptRows,
) -> Bool {
  counted_by(
    tables:,
    event: objective_event.Killed(
      target: unit,
      checklist_index: -1,
      difficulty: Creature2DifficultyId(0),
      hostile: False,
    ),
    quest:,
    index:,
    objective: row,
    scripts:,
  )
}

/// Whether a talk to the unit, of checklist index 0, counts for the objective.
pub fn talk_counted(
  tables tables: table_store.Tables,
  unit unit: target_group.Unit,
  quest quest: Int,
  index index: Int,
  objective row: quest_row.Objective,
) -> Bool {
  counted_by(
    tables:,
    event: objective_event.TalkedTo(target: unit, checklist_index: 0),
    quest:,
    index:,
    objective: row,
    scripts: objective.no_rows(),
  )
}

fn counted_by(
  tables tables: table_store.Tables,
  event event: objective_event.Event,
  quest quest: Int,
  index index: Int,
  objective row: quest_row.Objective,
  scripts scripts: objective.ScriptRows,
) -> Bool {
  objective.counts(
    tables:,
    event:,
    quest_id: quest,
    index:,
    objective: row,
    scripts:,
  )
}
