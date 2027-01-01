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
//// - Creature2 11061, Commander Durek: flags 24592 (bit 0 clear), faction 171, questIdGiven00 3480,
////   questIdReceive00 9071 and questIdReceive01 9112, and no kill objective names him.
////
//// A case that the client's rows do not hold is a row of these edited.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/combatant
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_quest
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

/// The creature of pane 5243, flags bit 0 set and no attack row of its own in any test here.
const pane_creature = 28_256

const pane_kill = 14_676

const other_kill = 15_996

/// Commander Durek: a quest giver and receiver of faction 171 (Hostile to the Dominion) with no attack row
/// of his own in any test here.
const quest_giver = 11_061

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
      gives_or_receives_quest: False,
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
    gives_or_receives_quest: False,
    creature:,
  )
    as "a kill-named creature that never strikes does not fight"
  assert !combatant.fights(
    kill_named: set.new(),
    has_attack_row: True,
    no_strike: True,
    gives_or_receives_quest: False,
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
    gives_or_receives_quest: False,
    creature: drawn_dead,
  )
    as "a drawn-dead creature the pane names fights, as one a type 8 objective names does"
  assert !combatant.fights(
    kill_named: combatant.kill_named(tables:, kills: set.new()),
    has_attack_row: False,
    no_strike: False,
    gives_or_receives_quest: False,
    creature: drawn_dead,
  )
    as "and with its row not accepted it is a body that fights no one"
}

pub fn an_area_passes_the_ultraform_reapers_by_whatever_names_them_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature2 58265 and 58281 have uiFlags bit 0x4000 and TargetGroup 9097 and 9096 name
  // them for kill objectives. The row of another creature stands in with each id and flag.
  let row = row_of(tables: fixture_tables.shared(), creature_id: pane_creature)
  let picked = fn(id) {
    combatant.area_pickable(
      kill_named: set.from_list([id]),
      creature: creature2.Creature2(..row, id:, ui_flags: 0x4000),
    )
  }
  assert !picked(58_265) && !picked(58_281)
    as "no area picks a Reaper, though a kill objective names it"
  assert picked(26_326)
    as "another creature the client refuses as a target, a Skeledroid Scrapper, is still picked"
}

/// The columns that make Creature2 11061 give and receive quests, each cleared.
const quest_columns_cleared = [
  #("questIdGiven00", Integer(0)),
  #("questIdReceive00", Integer(0)),
  #("questIdReceive01", Integer(0)),
]

/// Whether `fights` says the creature takes part in combat, with the quest input read from its row.
fn fights_with_no_kill_name(
  creature creature: creature2.Creature2,
  has_attack_row has_attack_row: Bool,
) -> Bool {
  fights_of(creature:, kill_named: set.new(), has_attack_row:)
}

pub fn a_creature_that_gives_or_receives_a_quest_with_no_attack_row_does_not_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  let creature =
    row_of(tables: fixture_tables.shared(), creature_id: quest_giver)
  assert !combatant.untargetable(creature:)
    as "Creature2 11061 has flags 24592, bit 0 clear: the bit 0 cut does not stop him"
  assert creature.quest_id_given00 == 3480
    && creature.quest_id_receive00 == 9071
    && creature.quest_id_receive01 == 9112
    as "he gives quest 3480 and receives 9071 and 9112"
  assert !fights_with_no_kill_name(creature:, has_attack_row: False)
    as "a quest giver with no attack row and no kill name does not fight"
}

pub fn the_same_row_with_its_quest_columns_cleared_still_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  // The edit is Creature2 11061's three quest columns set to 0: the only difference from the
  // row of the test above, so nothing else a quest giver is can be the reason it stops.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: quest_giver,
    with: quest_columns_cleared,
  )
  let creature = row_of(tables:, creature_id: quest_giver)
  assert !creature_quest.gives_or_receives_quest(creature)
    as "no quest column is left"
  assert fights_with_no_kill_name(creature:, has_attack_row: False)
    as "with no quest to give or receive the creature fights, as it does today"
}

pub fn a_quest_giver_with_an_attack_row_still_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  // 12 of the creatures that give or receive a quest and are Hostile to a player faction hold a
  // retail attack row in the play database (`creature_auto_attack`; Creature2 22759 also holds a
  // special row), and keep fighting: the row is what the cut waits for.
  let creature =
    row_of(tables: fixture_tables.shared(), creature_id: quest_giver)
  assert creature_quest.gives_or_receives_quest(creature)
    as "Creature2 11061 gives a quest"
  assert fights_with_no_kill_name(creature:, has_attack_row: True)
    as "a quest giver that holds an attack row fights"
}

pub fn a_quest_giver_a_kill_objective_names_still_fights_with_no_attack_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // No stored creature that gives or receives a quest and is Hostile to a player faction is
  // named by a kill objective (0 of 654 in the play database), so the row is an edit: Creature2
  // 28256, the creature of the kill table's pane 5243, given quest 3480 to give.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: pane_creature,
    with: [#("questIdGiven00", Integer(3480))],
  )
  let creature = row_of(tables:, creature_id: pane_creature)
  assert creature_quest.gives_or_receives_quest(creature)
    as "the edited row gives a quest"
  let fights = fn(kills) {
    fights_of(
      creature:,
      kill_named: combatant.kill_named(tables:, kills:),
      has_attack_row: False,
    )
  }
  assert fights(set.from_list([pane_kill]))
    as "the kill table names it by its pane, so it fights as a giver with no attack row"
  assert !fights(set.new())
    as "with its row not accepted nothing names it and it stays out of combat"
}

/// The Creature2 uiFlags bit that refuses a player's target.
const refused_ui_flag = 0x4000

/// An Ultraform Reaper, which no area picks.
const reaper_id = 58_265

/// The Skeledroid Scrapper: uiFlags 16416 (0x4020), faction 219, named by QuestObjective 17740.
const scrapper = 26_326

const scrapper_kill = 17_740

/// The Virtual Battle Beast: an ordinary enemy (flags bit 0 clear, uiFlags 0) that fights with
/// no attack row, no quest and no kill objective.
const beast = 73_464

fn fights_of(
  creature creature: creature2.Creature2,
  kill_named kill_named: set.Set(Int),
  has_attack_row has_attack_row: Bool,
) -> Bool {
  combatant.fights(
    kill_named:,
    has_attack_row:,
    no_strike: False,
    gives_or_receives_quest: creature_quest.gives_or_receives_quest(creature),
    creature:,
  )
}

pub fn a_kill_named_creature_with_ui_flags_0x4020_and_faction_219_does_not_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let creature = row_of(tables:, creature_id: scrapper)
  assert creature.ui_flags == 16_416 && creature.faction_id == 219
    as "Creature2 26326 has uiFlags 16416 (0x4020: bit 0x4000 refuses a target, bit 0x20 hides the nameplate) and faction 219"
  let kill_named =
    combatant.kill_named(tables:, kills: set.from_list([scrapper_kill]))
  assert set.contains(kill_named, scrapper)
    as "QuestObjective 17740 names the Scrapper"
  assert !fights_of(creature:, kill_named:, has_attack_row: False)
    as "no kill name arms a creature the client refuses a target"
}

/// Whether the creature of the shared tables' row, its uiFlags set to `ui_flags`, fights over
/// these inputs.
fn edited_fights(
  creature_id creature_id: Int,
  ui_flags ui_flags: Int,
  kill_named kill_named: set.Set(Int),
  has_attack_row has_attack_row: Bool,
) -> Bool {
  let row = row_of(tables: fixture_tables.shared(), creature_id:)
  fights_of(
    creature: creature2.Creature2(..row, ui_flags:),
    kill_named:,
    has_attack_row:,
  )
}

/// Whether the beast, its uiFlags set to `ui_flags`, fights with no kill name.
fn beast_fights(
  ui_flags ui_flags: Int,
  has_attack_row has_attack_row: Bool,
) -> Bool {
  edited_fights(
    creature_id: beast,
    ui_flags:,
    kill_named: set.new(),
    has_attack_row:,
  )
}

pub fn a_creature_with_only_ui_flags_0x4000_and_no_attack_row_does_not_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  assert beast_fights(ui_flags: 0, has_attack_row: False)
    as "the same row without the bit fights: the bit is the only difference"
  assert !beast_fights(ui_flags: 0x4000, has_attack_row: False)
    as "with bit 0x4000 it does not"
}

pub fn a_creature_with_ui_flags_0x4000_and_an_attack_row_does_not_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  assert beast_fights(ui_flags: 0, has_attack_row: True)
    as "the same row without the bit fights"
  assert !beast_fights(ui_flags: 0x4000, has_attack_row: True)
    as "an attack row of its own does not rescue it"
}

pub fn a_creature_with_ui_flags_0x4000_that_a_kill_objective_names_does_not_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  let kill_named =
    combatant.kill_named(
      tables: fixture_tables.shared(),
      kills: set.from_list([pane_kill]),
    )
  let fights = fn(ui_flags) {
    edited_fights(
      creature_id: pane_creature,
      ui_flags:,
      kill_named:,
      has_attack_row: False,
    )
  }
  assert fights(0) as "the pane's creature, kill-named, fights"
  assert !fights(0x4000) as "with bit 0x4000 the kill objective does not arm it"
}

pub fn a_creature_with_ui_flags_0x4000_that_gives_a_quest_does_not_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  let fights = fn(ui_flags) {
    edited_fights(
      creature_id: quest_giver,
      ui_flags:,
      kill_named: set.new(),
      has_attack_row: True,
    )
  }
  assert fights(0)
    as "Creature2 11061, a quest giver with an attack row, fights"
  assert !fights(0x4000)
    as "with bit 0x4000 it does not: the attack row that keeps a quest giver fighting does not rescue it"
}

pub fn a_creature_with_ui_flags_0x20_but_not_0x4000_fights_as_before_test() -> Nil {
  use <- owned_test.run(60_000)
  assert beast_fights(ui_flags: 0x20, has_attack_row: False)
    as "bit 0x20 hides the nameplate (LuaUnitShouldShowNamePlate, 0x140649c40) and changes nothing else"
}

pub fn a_creature_with_ui_flags_0x4100_does_not_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  let kill_named =
    combatant.kill_named(
      tables: fixture_tables.shared(),
      kills: set.from_list([pane_kill]),
    )
  let fights = fn(ui_flags) {
    edited_fights(
      creature_id: pane_creature,
      ui_flags:,
      kill_named:,
      has_attack_row: False,
    )
  }
  assert fights(0x100)
    as "a kill-named lying body fights (the rule of the type 2, 8 and 16 objectives)"
  assert !fights(0x4100)
    as "with bit 0x4000 as well it does not: the untargetable cut comes before the kill name"
  assert !beast_fights(ui_flags: 0x4100, has_attack_row: True)
    as "and an unnamed one stays out as the lying-body rule alone had it"
}

pub fn a_brought_attacker_fights_in_spite_of_the_untargetable_flag_only_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let flagged = fn(creature_id) {
    let row = row_of(tables:, creature_id:)
    creature2.Creature2(
      ..row,
      ui_flags: int.bitwise_or(row.ui_flags, refused_ui_flag),
    )
  }
  let reaper =
    creature2.Creature2(..flagged(scrapper), id: reaper_id, ui_flags: 0x4000)
  let drawn_dead =
    creature2.Creature2(..flagged(scrapper), ui_flags: refused_ui_flag + 0x100)
  let giver = flagged(quest_giver)
  // Each row: the creature, whether it holds an attack row, whether it never strikes,
  // whether it fights, and why.
  let rows = [
    #(flagged(scrapper), False, False, True, "only the flag keeps it out"),
    #(flagged(scrapper), True, True, False, "a creature that never strikes"),
    #(reaper, True, False, False, "a creature that no area picks"),
    #(drawn_dead, True, False, False, "a lying body that no kill names"),
    #(flagged(pane_creature), False, False, False, "an untargetable bystander"),
    #(giver, False, False, False, "a quest giver with no attack row"),
  ]
  use #(creature, has_attack_row, no_strike, expected, reason) <- list.each(
    rows,
  )
  assert combatant.refused_as_target(creature:) as reason
  assert combatant.attacker_fights(
      kill_named: set.new(),
      has_attack_row:,
      no_strike:,
      gives_or_receives_quest: creature_quest.gives_or_receives_quest(creature),
      creature:,
    )
    == expected
    as reason
}
