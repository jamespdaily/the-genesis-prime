//// Which creatures a kill objective names (`genesis_prime/data/world/combatant.kill_named`)
//// and so which fight. The client counts a unit of an objective's reward pane for the
//// objective whatever its type (`QuestObjectiveCountsUnit`, `0x140550c50`), so the type 5 rows
//// of the kill table name the creatures of their reward panes.
////
//// The client's rows in the fixture (`table_rows -- QuestObjective`, `-- TargetGroup`):
//// - QuestObjective 14676 and 14681: type 5, reward pane TargetGroup 5243, a type 1 group of
////   Creature2 28256 (flags 1073758209, bit 0 set: a player cannot target it; faction 962).
//// - QuestObjective 15996: type 5, reward pane 6336, a type 1 group of Creature2 9635.
////
//// A case that the client's rows do not hold is a row of these edited.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/combatant
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_faction
import gleam/dict
import gleam/set
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

/// The creature of pane 5243, flags bit 0 set and no attack row of its own in any test here.
const pane_creature = 28_256

const pane_kill = 14_676

const other_kill = 15_996

fn row_of(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> creature2.Creature2 {
  let assert Ok(row) = creature2.get(tables, Creature2Id(creature_id))
    as "the committed rows hold the creature"
  row
}

pub fn a_kill_table_row_names_only_the_creatures_of_its_own_reward_pane_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let named = fn(kills) { combatant.kill_named(tables:, kills:) }
  assert set.contains(named(set.from_list([pane_kill])), pane_creature)
    as "an accepted kill row names the creature of its pane"
  assert !set.contains(named(set.new()), pane_creature)
    as "with no accepted row the pane's creature is not named"
  // A row the load did not accept is not in `kills`, whatever its type and pane hold.
  assert !set.contains(named(set.from_list([pane_kill])), 9635)
    as "objective 15996 is not accepted, so its pane's creature is not named"
  assert set.contains(named(set.from_list([other_kill])), 9635)
    as "accepted, it names it"
  assert named(set.from_list([4_000_000])) == named(set.new())
    as "an id that is no QuestObjective row adds nothing and does not fail"
}

pub fn a_kill_row_whose_pane_group_is_missing_or_names_no_creature_row_does_not_fail_test() -> Nil {
  use <- owned_test.run(60_000)
  let kills = set.from_list([pane_kill])
  use tables <- fixture_tables.changed(
    table: "QuestObjective",
    id: pane_kill,
    with: [#("targetGroupIdRewardPane", Integer(0))],
  )
  assert !set.contains(combatant.kill_named(tables:, kills:), pane_creature)
    as "a row with no reward pane group adds nothing"
  use tables <- fixture_tables.changed(
    table: "QuestObjective",
    id: pane_kill,
    with: [#("targetGroupIdRewardPane", Integer(4_000_000))],
  )
  assert combatant.kill_named(tables:, kills:)
    == combatant.kill_named(tables:, kills: set.new())
    as "a pane group the client lacks adds nothing"
  use tables <- fixture_tables.changed(table: "TargetGroup", id: 5243, with: [
    #("data0", Integer(4_000_001)),
  ])
  let named = combatant.kill_named(tables:, kills:)
  assert set.contains(named, 4_000_001)
    as "a pane creature with no Creature2 row stays in the set, as named_creatures keeps it"
  let derived =
    creature_attack_guess.plan(
      names: dict.new(),
      tables:,
      kill_named: named,
      named: set.from_list([4_000_001]),
      summoned: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawns: [],
      factions: creature_faction.none(),
    )
  assert derived
    == creature_attack_guess.Derived(guesses: [], punching: [], no_strike: [])
    as "the guess has no row to judge it by and does not fail"
}

pub fn a_kill_table_creature_with_no_attack_row_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let creature = row_of(tables:, creature_id: pane_creature)
  assert creature.flags == 1_073_758_209 && creature.faction_id == 962
    as "Creature2 28256 has flags bit 0 (a player cannot target it) and faction 962"
  let fights = fn(kills) {
    combatant.fights(
      kill_named: combatant.kill_named(tables:, kills:),
      has_attack_row: False,
      no_strike: False,
      creature:,
    )
  }
  assert fights(set.from_list([pane_kill]))
    as "the kill table names it by its pane, so it fights with no attack row"
  assert !fights(set.new())
    as "with its row not accepted it stays out of combat: the cut is not weakened for another creature"
  // A creature that never strikes (the no-strike input) starts no fight whether or not a kill
  // objective names it (Jim 2026-12-04, decision b); the area still picks it.
  let kill_named =
    combatant.kill_named(tables:, kills: set.from_list([pane_kill]))
  assert !combatant.fights(
    kill_named:,
    has_attack_row: False,
    no_strike: True,
    creature:,
  )
    as "a kill-named creature that never strikes does not fight"
  assert !combatant.fights(
    kill_named: set.new(),
    has_attack_row: True,
    no_strike: True,
    creature:,
  )
    as "nor does one that is not kill-named, row or no row"
  assert combatant.area_pickable(kill_named:, creature:)
    as "the no-strike input does not change who an area picks"
  // A creature the client draws dead (uiFlags bit 8) that a kill objective names fights too
  // (`combatant`'s rule for the type 2, 8 and 16 objectives), the pane's creature as any.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: pane_creature,
    with: [#("uiFlags", Integer(0x100))],
  )
  let drawn_dead = row_of(tables:, creature_id: pane_creature)
  let kill_named =
    combatant.kill_named(tables:, kills: set.from_list([pane_kill]))
  assert combatant.fights(
    kill_named:,
    has_attack_row: False,
    no_strike: False,
    creature: drawn_dead,
  )
    as "a drawn-dead creature the pane names fights, as one a type 8 objective names does"
  assert !combatant.fights(
    kill_named: combatant.kill_named(tables:, kills: set.new()),
    has_attack_row: False,
    no_strike: False,
    creature: drawn_dead,
  )
    as "and with its row not accepted it is a body that fights no one"
}
