//// The standing_creature rows of the goals a player meets by moving through a creature, as
//// the content load checks them. Expected values come from these places.
//// - `support/touch_support`: quest 7759, its goal 18016 and Creature2 58900.
//// - Prerequisite 28688 `value0` 1: the slot of 18016 in quest 7759.
//// - Creature2 58866 names quest 7759 slot 0 by `questAnimStateId`; spell 1817 is its
////   activate spell.
//// - TargetGroup 8918: the reward pane of QuestObjective 14274, a virtual item's.

import genesis_prime/character/quest/standing_creature.{Row}
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/table/loader/store as table_store
import gleam/list
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/touch_support
import tools/owned_test

fn row() -> standing_creature.Row {
  Row(creature_id: touch_support.shard, objective_id: touch_support.objective)
}

fn refused(tables: table_store.Tables, name: String) -> Nil {
  let assert Error([refusal]) = standing_creature.select(rows: [row()], tables:)
    as name
  assert refusal.row == RowId(touch_support.shard) as name
  assert standing_creature.touch_goals(rows: [row()], tables:) == [] as name
}

pub fn a_touch_goals_row_that_does_not_fit_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let assert Ok(_) = standing_creature.select(rows: [row()], tables:)
    as "the row as the client has it"
  assert standing_creature.touch_goals(rows: [row()], tables:)
    == touch_support.goals()
  // #(case, table, row id, the cells changed)
  let rows = [
    #("a goal with a pane", "QuestObjective", 18_016, [
      #("targetGroupIdRewardPane", Integer(8918)),
    ]),
    #("a linked goal", "Creature2", 58_866, [
      #("questAnimObjectiveIndex", Integer(1)),
    ]),
    #("a creature with an activate spell", "Creature2", 58_900, [
      #("spell4IdActivate00", Integer(1817)),
    ]),
    #("a creature whose visibility names another slot", "Prerequisite", 28_688, [
      #("value0", Integer(2)),
    ]),
  ]
  list.each(rows, fn(one) {
    let #(name, table, id, cells) = one
    use changed <- fixture_tables.changed(table:, id:, with: cells)
    refused(character_tables.content_over(tables: changed), name)
  })
}
