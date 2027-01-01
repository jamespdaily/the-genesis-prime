//// The creatures that stand because a quest goal needs them. Expected values come from these
//// places.
//// - Creature2 32970 (faction 363), 33183 and 30808 (faction 219): each Friendly to both
////   player factions, with no quest, link, taxi node or service, so nothing else starts it.
//// - `QuestObjective.type.3` (12706 names 32970, 12715 names 33183) and `.type.11` (10369's
////   reward pane, TargetGroup 3509, lists 30808).
//// - Creature2 32975 (faction 363): a Friendly creature that no row of the ones passed names.

import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn
import genesis_prime/character/quest/standing_creature.{Row}
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_tables
import tools/owned_test

/// Whether the load starts one row of the creature with these standing creatures.
fn starts(creature_id creature_id: Int, standing standing: List(Int)) -> Bool {
  let tables = character_tables.content_tables()
  let selection =
    spawn.select_routed(
      kills: set.new(),
      rows: [
        spawn_support.creature_row_of(tables:, number: 1, creature_id:),
      ],
      tables:,
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
      sets: creature_set.none(),
      standing_creatures: set.from_list(standing),
      bound_of: spawn.no_bound,
      grounds: dict.new(),
    )
  assert selection.refusals == [] as int.to_string(creature_id)
  list.any(dict.values(selection.worlds), fn(world) {
    !dict.is_empty(world.by_id)
  })
}

pub fn a_creature_a_talk_or_cast_goal_names_starts_though_friendly_to_both_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([32_970, 33_183, 30_808], fn(creature) {
    let name = "Creature2 " <> int.to_string(creature)
    assert starts(creature_id: creature, standing: [creature]) as name
  })
}

pub fn a_creature_no_row_names_stays_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  assert !starts(creature_id: 32_975, standing: [32_970, 33_183, 30_808])
  assert !starts(creature_id: 32_970, standing: [])
}

pub fn a_standing_creature_row_the_client_would_not_allow_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let refused = fn(row: standing_creature.Row, name: String) {
    let assert Error([refusal]) = standing_creature.select(rows: [row], tables:)
      as name
    assert refusal.row == RowId(row.creature_id) as name
  }
  refused(Row(creature_id: 999_999, objective_id: 12_706), "no such creature")
  refused(Row(creature_id: 32_970, objective_id: 999_999), "no such goal")
  refused(
    Row(creature_id: 32_970, objective_id: 12_707),
    "a goal that names another creature",
  )
}
