//// What the tests of the creature_set table share: the rows a migrated database holds, the
//// unit a kill of a seeded creature is counted for, and whether that kill counts for an
//// objective (`creature_set_test` of `root/content` is the test of the table's load).

import genesis_prime/character/quest/objective
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/shared/creature/creature_set.{type Row}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_row
import support/content_support
import support/database_support

/// Every row of the creature_set table of a migrated database of its own, read by the
/// load's own query.
pub fn migrated_rows() -> List(Row) {
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    content_creature_set.rows(db: content_support.connect(database:))
    as "the query ran"
  rows
}

/// The unit a kill of the creature is counted for: its Creature2 id, the race of its row,
/// the set value the table gave it and no faction (a spawn's faction is not known here).
pub fn unit_of(
  tables tables: table_store.Tables,
  creature creature: Int,
  set_id set_id: Int,
) -> target_group.Unit {
  let assert Ok(row) = creature2.get(tables, Creature2Id(creature))
    as "the client's Creature2 holds the creature"
  target_group.Unit(
    creature_id: Creature2Id(creature),
    faction_id: Faction2Id(0),
    unit_race_id: creature2.unit_race_id(row),
    set_id:,
  )
}

/// Whether a kill of the unit counts for the objective at the index of the quest.
pub fn counted(
  tables tables: table_store.Tables,
  unit unit: target_group.Unit,
  quest quest: Int,
  index index: Int,
  objective row: quest_row.Objective,
) -> Bool {
  objective.counts(
    tables:,
    event: objective_event.Killed(target: unit),
    quest_id: quest,
    index:,
    objective: row,
    scripts: objective.no_rows(),
  )
}
