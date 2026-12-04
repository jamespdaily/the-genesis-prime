//// The attack a creature with no attack row of its own strikes with, as a marked guess
//// (`genesis_prime/shared/creature/creature_attack_guess`), run as the pure rule it is: the
//// creature's candidate and the client's tables in, guesses and the creatures that keep the
//// punch out. Expected values come from these places.
//// - The client's Spell4 text names the shared attacks by weapon family and number
////   (Spell4 34062: "Humanoid Shared 2H Staff - Auto-Attack - Tier 1"), so a family with two
////   spells gives the pair, #1 then #2. The client links no weapon to a spell
////   (`creature.ai_data`), so the join is a guess, marked (issue 1740).
//// - The weapon is `Creature2.itemIdDisplayItemRight`, an ItemDisplay row whose `objectModel`
////   path holds the family as its folder (`Art\Item\Weapon\<Folder>\...`); Item2Type
////   `itemSlotId` 20 is a weapon.
//// - A Friendly target is refused an attack (`0x1403ad540`), so a creature Friendly to both
////   player factions has no player to strike. The levels of the factions below are the
////   fixture's Faction2 and Faction2Relationship rows read as `faction_level` reads them:
////   219 is level 10 to Exile (167) and to Dominion (166); 171 is 10 to Exile and 0 to
////   Dominion; 170 is 0 to Exile and 10 to Dominion; 189 and 248 are 0 to both; 164 is 5 to
////   both; faction 0 has no row and is 5 to both; 1441 is 0 to Exile and 10 to Dominion.
//// - Creature2 27669 holds ItemDisplay 144 (a Staff model, Item2Type 50, slot 20), faction 248
////   and flags 16388 (bit 0 clear), uiFlags 0.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_attack_guess.{
  type Candidate, type Held, type Reason, Candidate, GroupHoldsSeveralSets,
  Guess, GuessRefused, HammerScytheSpear, HasRow, Held, HeldWeapon, Look,
  LookShare, NoDisplayRowFor, NoPlayerCanAttack, NoRetailGroupMate,
  NoSharedAttack, NotAWeapon, NothingHeld, Punch, TakesNoPartInCombat,
}
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

/// The creature the cases stand on: Creature2 27669, faction 248.
const staff_holder = 27_669

/// A faction Hostile to both player factions.
const hostile_faction = 248

/// A faction Friendly to both player factions.
const friendly_to_both = 219

/// The look group the look-share cases stand in: Creature2DisplayGroupEntry 26392 and the
/// others of group 28300 are its looks; the fixture's Creature2 rows 11710, 12487, 12537,
/// 12722, 13277 and 19041 hold it, none with a weapon.
const look_group = 28_300

/// The creature of `look_group` the look-share cases judge: Creature2 11710, no weapon,
/// flags 24722 (bit 0 clear) and uiFlags 0, so it fights.
const look_candidate = 11_710

/// The shared attacks of the claws, the pair the retail creatures of a look hold in the cases.
const claws = [2605, 2607]

/// A weapon of a folder, as the client's ItemDisplay `objectModel` holds the path (a real
/// backslash between segments).
fn weapon(folder folder: String) -> Held {
  Held(
    item_slot_id: 20,
    model: "Art\\Item\\Weapon\\" <> folder <> "\\Model\\WPN_Model.m3",
  )
}

/// A candidate that fights, has no row of its own and stands at one hostile spawn.
fn candidate(held held: Held) -> Candidate {
  Candidate(
    creature_id: staff_holder,
    held:,
    fights: True,
    has_own_attack_row: False,
    spawn_factions: [hostile_faction],
    own_faction: hostile_faction,
    summoned_only: False,
    look: Look(group_id: 0, mates: []),
    apart: None,
  )
}

/// A candidate that holds nothing, stands in `look_group` and has these retail look-mates'
/// spell sets.
fn looking(mates mates: List(List(Int))) -> Candidate {
  Candidate(
    ..candidate(held: NothingHeld),
    creature_id: look_candidate,
    look: Look(group_id: look_group, mates:),
  )
}

/// The plan over the fixture tables for creatures at one hostile spawn each, with these retail
/// rows stored (the rows the load hands in as both the table's rows and the retail ones).
fn planned_with(
  tables tables: table_store.Tables,
  rows rows: List(creature_auto_attack.Row),
  creatures creatures: List(Int),
) -> creature_attack_guess.Derived {
  creature_attack_guess.plan(
    tables:,
    kill_named: set.new(),
    named: set.new(),
    summoned: set.new(),
    kind_rows: [],
    special_rows: [],
    auto_attack_rows: rows,
    retail_rows: rows,
    spawns: list.map(creatures, fn(creature_id) {
      #(creature_id, hostile_faction)
    }),
    factions: creature_faction.none(),
  )
}

/// The one candidate judged on the fixture's tables.
fn judged(candidate candidate: Candidate) -> creature_attack_guess.Derived {
  creature_attack_guess.judge(
    candidates: [candidate],
    tables: fixture_tables.shared(),
  )
}

/// The one reason the one creature keeps the punch for.
fn reason_of(candidate candidate: Candidate) -> Reason {
  let assert creature_attack_guess.Derived(
    guesses: [],
    punching: [Punch(reason:, ..)],
  ) = judged(candidate:)
    as "the creature keeps the punch"
  reason
}

pub fn a_held_weapon_of_the_seven_families_gives_its_shared_attack_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let cases = [
    #("Pistols_1H", [27_545, 27_546]),
    #("Sword_2Hand", [32_867, 32_868]),
    #("Claws", [2605, 2607]),
    #("Shock_Paddle", [33_432, 33_433]),
    #("Sword_1Hand", [5960]),
    #("Staff", [34_062]),
    #("Rifle_2H", [2764]),
    #("HeavyGun", [2764]),
  ]
  list.each(cases, fn(one) {
    let #(folder, spells) = one
    let assert Ok(family) = creature_attack_guess.family_of_folder(folder:)
      as { "the folder " <> folder <> " names a family" }
    assert creature_attack_guess.spells_of(family:) == spells
      as { folder <> " gives its shared attacks in order" }
    assert judged(candidate: candidate(held: weapon(folder:)))
      == creature_attack_guess.Derived(
        guesses: [
          Guess(
            creature_id: staff_holder,
            spells:,
            basis: HeldWeapon(family),
            spawns: 1,
            apart: None,
          ),
        ],
        punching: [],
      )
      as { "a creature holding a " <> folder <> " is guessed its spells" }
  })
}

pub fn a_weapon_with_no_shared_attack_keeps_the_punch_and_says_why_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(["Hammer_2H", "Scythe", "Spear_2H"], fn(folder) {
    assert reason_of(candidate: candidate(held: weapon(folder:)))
      == HammerScytheSpear(folder:)
      as { folder <> " has no shared attack the guess names" }
  })
  list.each(["Misc_1H", "Wrench", "Psyblade", "Mace", "Scepter"], fn(folder) {
    assert reason_of(candidate: candidate(held: weapon(folder:)))
      == NoSharedAttack(folder: Some(folder))
      as { folder <> " has no shared attack in the client's Spell4 text" }
  })
  assert reason_of(
      candidate: candidate(held: Held(item_slot_id: 20, model: "")),
    )
    == NoSharedAttack(folder: None)
    as "a weapon whose model has no folder has none to read"
  assert reason_of(
      candidate: candidate(held: Held(item_slot_id: 43, model: "")),
    )
    == NotAWeapon
    as "a right-hand item whose Item2Type slot is not 20 is no weapon"
  assert reason_of(candidate: candidate(held: NothingHeld))
    == creature_attack_guess.NoRetailGroupMate
    as "no right-hand item and no retail look-mate: the look share is the one more signal, so the reason names it"
  assert reason_of(
      candidate: candidate(held: creature_attack_guess.NoDisplayRow(
        display_id: 99,
      )),
    )
    == NoDisplayRowFor(display_id: 99)
    as "a right-hand item whose ItemDisplay row the table lacks is no signal"
  let sentences =
    list.map(
      [
        HammerScytheSpear(folder: "Scythe"),
        NoSharedAttack(folder: Some("Mace")),
        NotAWeapon,
      ],
      fn(reason) { creature_attack_guess.describe_reason(reason:) },
    )
  assert list.unique(sentences) == sentences
    as "each reason has a sentence of its own"
  assert list.zip(list.map(sentences, string.lowercase), [
      "scythe",
      "mace",
      "not a weapon",
    ])
    |> list.all(fn(pair) { string.contains(pair.0, pair.1) })
    as "and each names what sets it apart"
}

pub fn a_creature_no_player_can_attack_gets_no_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  let guessed = fn(factions) {
    judged(
      candidate: Candidate(
        ..candidate(held: weapon(folder: "Staff")),
        spawn_factions: factions,
      ),
    ).guesses
    != []
  }
  assert !guessed([friendly_to_both])
    as "faction 219 is level 10 to both player factions, and a Friendly target is refused"
  assert guessed([171])
    as "171 is Friendly to Exile only: a Dominion player may attack it"
  assert guessed([170])
    as "170 is Friendly to Dominion only: an Exile player may attack it"
  assert guessed([189]) as "Hostile to both"
  assert guessed([164]) as "Neutral to both"
  assert guessed([0]) as "faction 0 has no relationship: level 5, Neutral"
}

pub fn a_creature_with_one_attackable_spawn_gets_the_guess_and_one_with_none_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  let spawns = fn(factions) {
    judged(
      candidate: Candidate(
        ..candidate(held: weapon(folder: "Staff")),
        spawn_factions: factions,
      ),
    )
  }
  let assert [Guess(spawns: 3, ..)] =
    spawns([friendly_to_both, friendly_to_both, 171]).guesses
    as "one spawn a player can attack is enough, and all three spawns count"
  let assert [Punch(reason: NoPlayerCanAttack, spawns: 2, ..)] =
    spawns([friendly_to_both, friendly_to_both]).punching
    as "every spawn at 219: no player can attack the creature"
  // The faction the creature_faction table chooses beats the faction of the spawn's row
  // (`creature_faction.chosen_of`): Creature2 27669 is Hostile at 248 and Friendly at 219.
  let tables = fixture_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(staff_holder))
    as "Creature2 27669 is a fixture row"
  let candidate_with = fn(factions) {
    creature_attack_guess.candidate_of(
      creature: row,
      tables:,
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      with_attack_row: set.new(),
      with_any_row: set.new(),
      spawn_factions: dict.from_list([#(staff_holder, [248, 248])]),
      retail_by_group: dict.new(),
      factions:,
    )
  }
  let unchosen = candidate_with(creature_faction.none())
  assert unchosen.spawn_factions == [248, 248]
    as "with no choice the spawn rows' factions stand"
  assert unchosen.held != NothingHeld
    && unchosen.fights
    && !unchosen.has_own_attack_row
    as "the candidate reads the staff, the fight and the lack of a row"
  assert { judged(candidate: unchosen) }.guesses != []
    as "a Hostile faction is attackable: the guess is given"
  let chosen =
    candidate_with(
      creature_faction.Factions(
        by_creature: dict.from_list([#(staff_holder, friendly_to_both)]),
      ),
    )
  assert chosen.spawn_factions == [219, 219]
    as "the chosen faction replaces the row's for every spawn"
  assert reason_of(candidate: chosen) == NoPlayerCanAttack
    as "and it is the Friendly 219, so no guess"
}

pub fn a_creature_that_takes_no_part_in_combat_gets_no_guess_unless_a_kill_objective_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // uiFlags bit 8 draws the creature lying dead; flags bit 0 is a creature a player cannot
  // target (`genesis_prime/data/world/combatant.fights`).
  let cases = [
    #("drawn lying down", "uiFlags", 0x100),
    #("untargetable with no row", "flags", 16_389),
  ]
  list.each(cases, fn(one) {
    let #(name, column, value) = one
    use tables <- fixture_tables.changed(
      table: "Creature2",
      id: staff_holder,
      with: [#(column, Integer(value))],
    )
    let assert Ok(row) = creature2.get(tables:, id: Creature2Id(staff_holder))
    let judged_with = fn(kill_named) {
      creature_attack_guess.judge(
        candidates: [
          creature_attack_guess.candidate_of(
            creature: row,
            tables:,
            kill_named:,
            named: set.new(),
            summoned: set.new(),
            with_attack_row: set.new(),
            with_any_row: set.new(),
            spawn_factions: dict.from_list([#(staff_holder, [hostile_faction])]),
            retail_by_group: dict.new(),
            factions: creature_faction.none(),
          ),
        ],
        tables:,
      )
    }
    let unnamed = judged_with(set.new())
    assert unnamed.guesses == []
      && list.map(unnamed.punching, fn(punch) { punch.reason })
      == [TakesNoPartInCombat]
      as { name <> ": it fights no one, so no guess" }
    let named = judged_with(set.from_list([staff_holder]))
    assert list.map(named.guesses, fn(guess) { guess.spells }) == [[34_062]]
      as {
        name <> ", named by a kill objective: it fights, so it gets the guess"
      }
  })
}

pub fn a_creature_with_a_row_of_its_own_keeps_its_attack_test() -> Nil {
  use <- owned_test.run(60_000)
  let kind_row =
    creature_kind.Row(
      creature_id: staff_holder,
      respawn_ms: 60_000,
      attack_spell4_id: 5649,
      attack_interval_ms: 1500,
      guard: None,
    )
  let plan = fn(kind_rows, special_rows, auto_attack_rows) {
    creature_attack_guess.plan(
      tables: fixture_tables.shared(),
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      kind_rows:,
      special_rows:,
      auto_attack_rows:,
      retail_rows: [],
      spawns: [#(staff_holder, hostile_faction)],
      factions: creature_faction.none(),
    )
  }
  let kept = fn(derived: creature_attack_guess.Derived) {
    assert derived.guesses == [] as "no guess"
    list.map(derived.punching, fn(punch) { punch.reason })
  }
  assert kept(
      plan([], [], [
        creature_auto_attack.Row(
          creature_id: staff_holder,
          spell4_id: 5649,
          order_index: 0,
        ),
      ]),
    )
    == [HasRow]
    as "a retail auto-attack row"
  assert kept(plan([kind_row], [], [])) == [HasRow]
    as "a creature_kind row of its own"
  let special_only =
    plan(
      [],
      [
        creature_special.Row(
          creature_id: staff_holder,
          spell4_id: 5652,
          order_index: 0,
          cooldown_ms: 10_000,
        ),
      ],
      [],
    )
  assert list.map(special_only.guesses, fn(guess) { guess.spells })
    == [[34_062]]
    as "a special is a cast besides an attack, so a creature with only one still gets the guess"
}

pub fn a_guess_the_creature_cannot_strike_with_is_dropped_and_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4Effects 184715, a damage row of Spell4 34062, gets a tick time; a periodic
  // damage row is one the attack rule refuses (`creature_attack.evaluated`).
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 184_715,
    with: [#("tickTime", Integer(1500))],
  )
  let derived =
    creature_attack_guess.judge(
      candidates: [candidate(held: weapon(folder: "Staff"))],
      tables:,
    )
  let assert creature_attack_guess.Derived(
    guesses: [],
    punching: [
      Punch(
        creature_id: 27_669,
        reason: GuessRefused(spell4_id: 34_062, rule:),
        spawns: 1,
      ),
    ],
  ) = derived
    as "the refused guess leaves the punch and names the spell"
  assert string.contains(rule, "34062")
    as "the refusal's sentence names the spell too"
  assert creature_attack_guess.guess_rows(derived:) == []
    as "no row reaches the kinds, so the load's start does not fail"
}

pub fn a_creature_takes_the_set_its_retail_look_mates_all_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 12487, 12537 and 13277 hold look group 28300 with the candidate 11710, and
  // each holds the claws' pair in the stored retail rows.
  let tables = fixture_tables.shared()
  let rows =
    list.flat_map([12_487, 12_537, 13_277], fn(creature_id) {
      creature_attack_guess.rows_of(creature_id:, spells: claws)
    })
  assert planned_with(tables:, rows:, creatures: [look_candidate])
    == creature_attack_guess.Derived(
      guesses: [
        Guess(
          creature_id: look_candidate,
          spells: claws,
          basis: LookShare(group_id: look_group, mates: 3),
          spawns: 1,
          apart: None,
        ),
      ],
      punching: [],
    )
    as "three retail creatures of the group hold one set: the creature takes it, marked with the group and the three"
  let assert [guess] =
    judged(candidate: looking(mates: [claws, claws, claws])).guesses
  assert guess.spells == claws
    as "the pure rule gives the same set for the same mates"
}

pub fn the_set_keeps_the_order_the_retail_rows_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows of two creatures given in the order a table scan might return them: the pair's
  // second spell first, the creatures interleaved. `refs_of` sorts a creature's rows by
  // order_index, and the guess keeps that order.
  let row = fn(creature_id, spell4_id, order_index) {
    creature_auto_attack.Row(creature_id:, spell4_id:, order_index:)
  }
  let rows = [
    row(12_487, 2607, 1),
    row(12_537, 2607, 1),
    row(12_487, 2605, 0),
    row(12_537, 2605, 0),
  ]
  let derived =
    planned_with(tables: fixture_tables.shared(), rows:, creatures: [
      look_candidate,
    ])
  assert list.map(derived.guesses, fn(guess) { guess.spells }) == [claws]
    as "the spells keep the order of order_index, #1 then #2, not the order the rows came in"
}

pub fn a_group_whose_mates_hold_two_sets_gives_nothing_and_says_why_test() -> Nil {
  use <- owned_test.run(60_000)
  let derived = judged(candidate: looking(mates: [claws, [5649]]))
  assert derived.guesses == []
    as "one mate holds the claws' pair and another the punch: no set is the group's"
  let assert [Punch(creature_id: 11_710, reason:, spawns: 1)] = derived.punching
    as "the creature is counted as punching"
  assert reason == GroupHoldsSeveralSets
  assert reason_of(candidate: looking(mates: [claws, list.reverse(claws)]))
    == GroupHoldsSeveralSets
    as "the same spells in another order are another set: the order is part of the set"
}

pub fn a_creature_with_no_retail_look_mate_keeps_the_punch_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let punched = fn(tables, rows) {
    let derived = planned_with(tables:, rows:, creatures: [look_candidate])
    assert derived.guesses == [] as "no guess"
    list.map(derived.punching, fn(punch) { punch.reason })
  }
  assert punched(tables, []) == [NoRetailGroupMate]
    as "a look group with no retail creature gives nothing to share"
  // Group id 0 is no look: Creature2 11710 and 12487 both hold it here, and 12487 holds the
  // claws' pair in the retail rows, but 0 shares with no one (7 Creature2 rows hold 0).
  use tables <- fixture_tables.changes(edits: [
    #("Creature2", look_candidate, [#("creature2DisplayGroupId", Integer(0))]),
    #("Creature2", 12_487, [#("creature2DisplayGroupId", Integer(0))]),
  ])
  assert punched(
      tables,
      creature_attack_guess.rows_of(creature_id: 12_487, spells: claws),
    )
    == [NoRetailGroupMate]
    as "two creatures of group 0 are not look-mates"
}

pub fn one_retail_look_mate_is_enough_and_is_counted_apart_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert [Guess(spells:, basis:, ..)] =
    judged(candidate: looking(mates: [claws])).guesses
    as "one retail creature in the group gives the guess"
  assert spells == claws
  assert basis == LookShare(group_id: look_group, mates: 1)
    as "the basis carries the sample size 1, so the coverage measure counts it apart"
  let tables = fixture_tables.shared()
  assert list.map(
      planned_with(
        tables:,
        rows: creature_attack_guess.rows_of(creature_id: 12_487, spells: claws),
        creatures: [look_candidate],
      ).guesses,
      fn(guess) { guess.basis },
    )
    == [LookShare(group_id: look_group, mates: 1)]
    as "and so does one stored retail creature"
}

pub fn a_held_weapon_guess_wins_over_the_look_share_test() -> Nil {
  use <- owned_test.run(60_000)
  let staff =
    Candidate(
      ..candidate(held: weapon(folder: "Staff")),
      look: Look(group_id: look_group, mates: [claws, claws]),
    )
  // A creature that holds nothing and shares the look is judged beside it, so the case shows
  // the look share is read at all.
  let sibling = looking(mates: [claws, claws])
  let derived =
    creature_attack_guess.judge(
      candidates: [staff, sibling],
      tables: fixture_tables.shared(),
    )
  let assert [
    Guess(creature_id: first, spells:, basis:, ..),
    Guess(creature_id: second, spells: sibling_spells, basis: sibling_basis, ..),
  ] = derived.guesses
    as "the staff holder and the sibling are both guessed"
  assert first == staff_holder && second == look_candidate
  assert sibling_spells == claws
    && sibling_basis == LookShare(group_id: look_group, mates: 2)
    as "the creature holding nothing takes the mates' set"
  assert spells == [34_062]
    as "the staff's shared attack, not the mates' claws: the held weapon is first"
  let assert Ok(family) =
    creature_attack_guess.family_of_folder(folder: "Staff")
  assert basis == HeldWeapon(family)
}

pub fn a_weapon_with_no_guess_falls_through_to_the_look_share_test() -> Nil {
  use <- owned_test.run(60_000)
  let hammer = fn(mates) {
    Candidate(
      ..candidate(held: weapon(folder: "Hammer_2H")),
      look: Look(group_id: look_group, mates:),
    )
  }
  let assert [Guess(spells:, basis:, ..)] =
    judged(candidate: hammer([claws, claws])).guesses
    as "a hammer gives no guess of its own, so the group's one set is taken"
  assert spells == claws
  assert basis == LookShare(group_id: look_group, mates: 2)
  assert reason_of(candidate: hammer([]))
    == HammerScytheSpear(folder: "Hammer_2H")
    as "with no retail look-mate the creature keeps the hammer's reason"
  assert reason_of(candidate: hammer([claws, [5649]]))
    == HammerScytheSpear(folder: "Hammer_2H")
    as "and so does one whose mates hold two sets"
}

pub fn only_stored_rows_feed_the_join_never_another_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 27669 holds a staff and is moved into look group 28300 with 11710, which holds
  // nothing. No stored row of any kind is in the group, so 27669 is guessed (the staff) and
  // 11710 has no retail look-mate: a guess is not a stored row.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: staff_holder,
    with: [#("creature2DisplayGroupId", Integer(look_group))],
  )
  let derived =
    planned_with(tables:, rows: [], creatures: [staff_holder, look_candidate])
  assert list.map(derived.guesses, fn(guess) { guess.creature_id })
    == [staff_holder]
    as "the staff holder is guessed from its weapon"
  assert list.map(derived.punching, fn(punch) {
      #(punch.creature_id, punch.reason)
    })
    == [#(look_candidate, NoRetailGroupMate)]
    as "its look-mate does not take that guess"
  // With a stored row for a third creature of the group, the same two creatures divide as
  // the rule says: the staff holder keeps its weapon's guess and the other takes the row's set.
  let rows = creature_attack_guess.rows_of(creature_id: 12_487, spells: claws)
  let with_row =
    planned_with(tables:, rows:, creatures: [staff_holder, look_candidate])
  assert list.map(with_row.guesses, fn(guess) {
      #(guess.creature_id, guess.spells)
    })
    == [#(look_candidate, claws), #(staff_holder, [34_062])]
    as "a stored row of a group-mate feeds the join, and the staff holder's guess still does not"
}

pub fn a_look_share_set_a_creature_cannot_strike_with_is_dropped_and_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4Effects 184715, a damage row of Spell4 34062, gets a tick time; a periodic
  // damage row is one the attack rule refuses (`creature_attack.evaluated`). The mates' set is
  // that spell, which the look-share guess hands the creature.
  let staff_set = [34_062]
  let derived = judged(candidate: looking(mates: [staff_set, staff_set]))
  assert list.map(derived.guesses, fn(guess) { guess.spells }) == [staff_set]
    as "unchanged, the mates' set is a guess the creature can strike with"
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 184_715,
    with: [#("tickTime", Integer(1500))],
  )
  let derived =
    creature_attack_guess.judge(
      candidates: [looking(mates: [staff_set, staff_set])],
      tables:,
    )
  let assert creature_attack_guess.Derived(
    guesses: [],
    punching: [
      Punch(
        creature_id: 11_710,
        reason: GuessRefused(spell4_id: 34_062, rule:),
        spawns: 1,
      ),
    ],
  ) = derived
    as "the refused set leaves the punch and names the spell"
  assert string.contains(rule, "34062")
    as "the refusal's sentence names the spell too"
  assert creature_attack_guess.guess_rows(derived:) == []
    as "no row reaches the kinds, so the load's start does not fail"
  // A held-weapon guess that is refused does not fall through to the look share (first fit:
  // the weapon fits, and only its spell is refused), though the mates hold a set it could take.
  let staff_with_mates =
    Candidate(
      ..candidate(held: weapon(folder: "Staff")),
      look: Look(group_id: look_group, mates: [claws, claws]),
    )
  let assert creature_attack_guess.Derived(
    guesses: [],
    punching: [Punch(reason: GuessRefused(spell4_id: 34_062, ..), ..)],
  ) = creature_attack_guess.judge(candidates: [staff_with_mates], tables:)
    as "a staff holder whose own guess is refused keeps the punch and does not take the claws of its look group"
  Nil
}

pub fn every_creature_is_guessed_or_counted_once_by_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  // Fixture creatures with their own faction: 27669 holds a staff (248, two spawns), 24176
  // claws (218), 24691 a rifle (218), 11950 pistols (170), 14395 a rifle but is Friendly to
  // both (219), 11061 holds nothing and shares its look with no retail creature (171) and
  // 30233 holds a Sword_1Hand whose Item2Type slot is 43 (1017). 11710 and 12722 hold nothing
  // and share look group 28300 with 12487 and 12537, which hold the claws' pair in the stored
  // retail rows; 11071 shares group 23899 with 12518 (claws) and 25977 (the punch).
  let spawns = [
    #(27_669, 248),
    #(27_669, 248),
    #(24_176, 218),
    #(24_691, 218),
    #(11_950, 170),
    #(14_395, 219),
    #(11_061, 171),
    #(30_233, 1017),
    #(11_710, 248),
    #(12_722, 248),
    #(11_071, 248),
  ]
  let rows =
    list.flatten([
      creature_attack_guess.rows_of(creature_id: 12_487, spells: claws),
      creature_attack_guess.rows_of(creature_id: 12_537, spells: claws),
      creature_attack_guess.rows_of(creature_id: 12_518, spells: claws),
      creature_attack_guess.rows_of(creature_id: 25_977, spells: [5649]),
    ])
  let derived =
    creature_attack_guess.plan(
      tables: fixture_tables.shared(),
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: rows,
      retail_rows: rows,
      spawns:,
      factions: creature_faction.none(),
    )
  let guessed = list.map(derived.guesses, fn(guess) { guess.creature_id })
  let punching = list.map(derived.punching, fn(punch) { punch.creature_id })
  let creatures =
    spawns
    |> list.map(fn(spawn) { spawn.0 })
    |> list.unique
    |> list.sort(int.compare)
  assert list.sort(list.append(guessed, punching), int.compare) == creatures
    as "every creature with a spawn is in exactly one list, once"
  assert list.all(guessed, fn(creature) { !list.contains(punching, creature) })
    as "no creature is in both lists"
  let spawn_total =
    list.fold(derived.guesses, 0, fn(sum, guess) { sum + guess.spawns })
    + list.fold(derived.punching, 0, fn(sum, punch) { sum + punch.spawns })
  assert spawn_total == list.length(spawns) as "the spawns add up too"
  assert list.contains(guessed, staff_holder) as "the staff holder is guessed"
  assert list.contains(punching, 14_395)
    as "the rifle holder Friendly to both punches"
  let reasons = list.map(derived.punching, fn(punch) { punch.reason })
  assert list.contains(reasons, NotAWeapon)
    as "the slot 43 Sword_1Hand holder punches as no weapon"
  assert list.contains(reasons, NoRetailGroupMate)
    as "the holder of nothing in a look group with no retail creature punches for it"
  assert list.contains(reasons, GroupHoldsSeveralSets)
    as "the holder of nothing in a group of two sets punches for it"
  assert list.map(derived.guesses, fn(guess) { guess.basis })
    |> list.contains(LookShare(group_id: look_group, mates: 2))
    as "the look-share guesses name the group and its two retail creatures"
  let lines = string.join(creature_attack_guess.report(derived:), "\n")
  list.each(derived.punching, fn(punch) {
    assert string.contains(
      lines,
      creature_attack_guess.describe_reason(reason: punch.reason),
    )
      as "each reason is a line of the report"
  })
}

/// The creature the no-spawn cases stand on: Creature2 24176 holds claws, faction 218 (Hostile
/// to a player faction) and flags with bit 0 clear.
const claws_holder = 24_176

/// The plan over the fixture tables for creatures the objectives name and no stored spawn
/// stands: `named` is also the kill-named set, so a creature that fights only because a kill
/// objective names it is judged as one.
fn planned_named(
  tables tables: table_store.Tables,
  named named: List(Int),
  spawns spawns: List(#(Int, Int)),
  rows rows: List(creature_auto_attack.Row),
  factions factions: creature_faction.Factions,
) -> creature_attack_guess.Derived {
  creature_attack_guess.plan(
    tables:,
    kill_named: set.from_list(named),
    named: set.from_list(named),
    summoned: set.new(),
    kind_rows: [],
    special_rows: [],
    auto_attack_rows: rows,
    retail_rows: rows,
    spawns:,
    factions:,
  )
}

pub fn a_named_creature_with_no_spawn_takes_the_guess_of_its_held_weapon_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 24176 holds ItemDisplay's claws model (Item2Type slot 20) at its own faction
  // 218, and no stored spawn stands it: a kill objective names it.
  let derived =
    planned_named(
      tables: fixture_tables.shared(),
      named: [claws_holder],
      spawns: [],
      rows: [],
      factions: creature_faction.none(),
    )
  let assert Ok(family) =
    creature_attack_guess.family_of_folder(folder: "Claws")
  assert derived
    == creature_attack_guess.Derived(
      guesses: [
        Guess(
          creature_id: claws_holder,
          spells: claws,
          basis: HeldWeapon(family),
          spawns: 0,
          apart: None,
        ),
      ],
      punching: [],
    )
    as "the claws' pair, #1 then #2, with no spawn counted"
}

pub fn a_named_creature_no_player_can_attack_keeps_the_punch_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 14395 holds a rifle at its own faction 219, Friendly to both player factions.
  let derived =
    planned_named(
      tables: fixture_tables.shared(),
      named: [14_395],
      spawns: [],
      rows: [],
      factions: creature_faction.none(),
    )
  assert derived
    == creature_attack_guess.Derived(guesses: [], punching: [
      Punch(creature_id: 14_395, reason: NoPlayerCanAttack, spawns: 0),
    ])
    as "no player can attack it at its own faction, so it punches, with no spawn counted"
}

pub fn a_creature_with_stored_spawns_and_an_objective_is_judged_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Creature2 27669 is Hostile at its own faction 248; its two stored spawns are at 219.
  let derived =
    planned_named(
      tables:,
      named: [staff_holder],
      spawns: [
        #(staff_holder, friendly_to_both),
        #(staff_holder, friendly_to_both),
      ],
      rows: [],
      factions: creature_faction.none(),
    )
  assert derived
    == creature_attack_guess.Derived(guesses: [], punching: [
      Punch(creature_id: staff_holder, reason: NoPlayerCanAttack, spawns: 2),
    ])
    as "one verdict, read from the two stored spawns' factions and not from its own: named and spawned is not judged twice"
  let spawned =
    planned_named(
      tables:,
      named: [staff_holder],
      spawns: [
        #(staff_holder, hostile_faction),
        #(staff_holder, hostile_faction),
      ],
      rows: [],
      factions: creature_faction.none(),
    )
  assert list.map(spawned.guesses, fn(guess) {
      #(guess.creature_id, guess.spawns)
    })
    == [#(staff_holder, 2)]
    as "one guess, counting its two stored spawns"
}

pub fn a_chosen_faction_replaces_the_creatures_own_for_a_creature_with_no_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let chosen =
    creature_faction.Factions(
      by_creature: dict.from_list([#(claws_holder, friendly_to_both)]),
    )
  assert planned_named(
      tables:,
      named: [claws_holder],
      spawns: [],
      rows: [],
      factions: chosen,
    ).punching
    == [Punch(creature_id: claws_holder, reason: NoPlayerCanAttack, spawns: 0)]
    as "the creature_faction row's 219 wins over the row's 218, as a placed spawn's faction does"
  assert planned_named(
      tables:,
      named: [claws_holder],
      spawns: [],
      rows: [],
      factions: creature_faction.none(),
    ).guesses
    != []
    as "without the row the own faction 218 stands and the creature is guessed"
}

pub fn a_creature_that_does_not_fight_is_not_judged_test() -> Nil {
  use <- owned_test.run(60_000)
  // uiFlags bit 8 draws Creature2 27669 lying dead, and no kill objective names it, so it
  // takes no part in combat (`combatant.fights`); a click or talk objective names it only.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: staff_holder,
    with: [#("uiFlags", Integer(0x100))],
  )
  let derived =
    creature_attack_guess.plan(
      tables:,
      kill_named: set.new(),
      named: set.from_list([staff_holder]),
      summoned: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawns: [],
      factions: creature_faction.none(),
    )
  assert derived
    == creature_attack_guess.Derived(guesses: [], punching: [
      Punch(creature_id: staff_holder, reason: TakesNoPartInCombat, spawns: 0),
    ])
    as "it is counted as taking no part in combat, with no spawn"
}

pub fn the_attack_guess_judges_28256_when_the_pane_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 28256 (flags bit 0, faction 962) is the creature of the reward pane of the kill
  // table's QuestObjective 14676 and 14681: with the row accepted it is kill-named, so it takes
  // part in combat and the guess judges it; with no row it takes no part (a player cannot
  // target it, and no retail row gives it an attack).
  let tables = fixture_tables.shared()
  let planned = fn(kills, rows) {
    creature_attack_guess.plan_of_rows(
      tables:,
      kills:,
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: rows,
      retail_rows: rows,
      spawn_rows: [],
      named: set.from_list([28_256]),
      factions: creature_faction.none(),
    )
  }
  assert planned(set.new(), [])
    == creature_attack_guess.Derived(guesses: [], punching: [
      Punch(creature_id: 28_256, reason: TakesNoPartInCombat, spawns: 0),
    ])
    as "with no kill row it is reported as taking no part in combat"
  let judged = planned(set.from_list([14_676]), [])
  assert !list.contains(
    judged.punching,
    Punch(creature_id: 28_256, reason: TakesNoPartInCombat, spawns: 0),
  )
    as "with the kill row accepted it is no longer reported as taking no part in combat"
  assert list.any(judged.punching, fn(punch) { punch.creature_id == 28_256 })
    || list.any(judged.guesses, fn(guess) { guess.creature_id == 28_256 })
    as "it is judged: a guess or a reason to keep the punch"
  let with_row =
    list.flat_map([28_256], fn(creature_id) {
      creature_attack_guess.rows_of(creature_id:, spells: claws)
    })
  assert planned(set.from_list([14_676]), with_row).punching
    == [Punch(creature_id: 28_256, reason: HasRow, spawns: 0)]
    as "with a retail row it stays HasRow, as before"
  assert planned(set.new(), with_row).punching
    == [Punch(creature_id: 28_256, reason: HasRow, spawns: 0)]
    as "and with no kill row too: no change"
}

pub fn a_turret_with_no_spawn_gets_the_turret_outcome_test() -> Nil {
  use <- owned_test.run(60_000)
  // CreationTypeEnum 13 stands as a Turret, which starts as a fighting Turret only for a
  // creature with a kind row; the stored Turret rows are left out of the plan the same way
  // (`nonplayer_spawns`), so a guess does not change what the creature is.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: staff_holder,
    with: [#("CreationTypeEnum", Integer(13))],
  )
  assert planned_named(
      tables:,
      named: [staff_holder],
      spawns: [],
      rows: [],
      factions: creature_faction.none(),
    )
    == creature_attack_guess.Derived(guesses: [], punching: [])
    as "a named Turret with no spawn is neither guessed nor counted as punching"
}

pub fn the_look_share_and_species_word_rules_judge_a_creature_with_no_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let rows =
    list.flat_map([12_487, 12_537], fn(creature_id) {
      creature_attack_guess.rows_of(creature_id:, spells: claws)
    })
  let with_spawn = planned_with(tables:, rows:, creatures: [look_candidate])
  let without =
    planned_named(
      tables:,
      named: [look_candidate],
      spawns: [],
      rows:,
      factions: creature_faction.Factions(
        by_creature: dict.from_list([#(look_candidate, hostile_faction)]),
      ),
    )
  assert list.map(without.guesses, fn(guess) { #(guess.spells, guess.basis) })
    == list.map(with_spawn.guesses, fn(guess) { #(guess.spells, guess.basis) })
    && without.guesses != []
    as "the creature takes the claws of its look group's two retail creatures with no spawn as with one"
  assert list.map(without.guesses, fn(guess) { guess.spawns }) == [0]
    as "and counts no spawn"
  // Two sets in the group: the verdict is the same reason with no spawn.
  let mixed = [
    creature_auto_attack.Row(
      creature_id: 12_487,
      spell4_id: 2605,
      order_index: 0,
    ),
    creature_auto_attack.Row(
      creature_id: 12_537,
      spell4_id: 5649,
      order_index: 0,
    ),
  ]
  assert planned_named(
      tables:,
      named: [look_candidate],
      spawns: [],
      rows: mixed,
      factions: creature_faction.Factions(
        by_creature: dict.from_list([#(look_candidate, hostile_faction)]),
      ),
    ).punching
    == [
      Punch(
        creature_id: look_candidate,
        reason: GroupHoldsSeveralSets,
        spawns: 0,
      ),
    ]
    as "a group of two sets gives the same reason with no spawn"
}
