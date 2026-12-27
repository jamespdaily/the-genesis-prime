//// The attack a creature with no attack row of its own strikes with, as a marked guess
//// (`genesis_prime/shared/creature/creature_attack_guess`), run as the pure rule it is: the
//// creature's candidate and the client's tables in, guesses and the creatures that keep the
//// punch out. Expected values come from these places.
//// - The client's Spell4 text names the shared attacks by weapon family and number
////   (Spell4 34062: "Humanoid Shared 2H Staff - Auto-Attack - Tier 1"), so a family with two
////   spells gives the pair, #1 then #2. The client links no weapon to a spell
////   (`creature.ai_data`), so the join is a guess, marked.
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

import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/combatant
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_attack_guess.{
  type Candidate, type Guess, type Held, type Kin, type Reason, Candidate,
  Frizlet, Gronyx, GroupHoldsSeveralSets, Guess, GuessRefused, HammerScytheSpear,
  HasRow, Held, HeldWeapon, Jabbit, Look, LookShare, NoDisplayRowFor,
  NoPlayerCanAttack, NoRetailGroupMate, NoSharedAttack, NoStrike, NoTurretSpell,
  NotAWeapon, NothingHeld, OfSpecies, OfTurret, Prop, Punch, SpeciesWord, Spider,
  Splorg, Squirg, Summoned, TakesNoPartInCombat, TurretRace, Vind,
}
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import shared/creature/by_name_support
import shared/creature/spawn_support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// The creature the cases stand on: Creature2 27669, faction 248.
const staff_holder = 27_669

/// Commander Durek: gives quest 3480 and holds no attack row of his own.
const quest_giver = 11_061

/// His faction, Hostile to the Dominion (Faction2Relationship 685).
const quest_giver_faction = 171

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
    no_strike_class: None,
    kin: None,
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
    names: dict.new(),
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
    no_strike: [],
  ) = judged(candidate:)
    as "the creature keeps the punch"
  reason
}

/// The candidate as a creature of the no-strike class "prop" (the cells of the Creature2 row
/// that make one are `class_row`'s).
fn classed(candidate candidate: Candidate) -> Candidate {
  Candidate(..candidate, no_strike_class: Some(Prop))
}

/// The reasons of the creatures judged to never strike, in order.
fn no_strike_reasons(
  derived derived: creature_attack_guess.Derived,
) -> List(Reason) {
  list.map(derived.no_strike, fn(punch) { punch.reason })
}

/// The look creature's Creature2 row (11710: holds nothing, flags bit 0 clear, uiFlags 0, so it
/// fights) with its race and archetype set to these, as `candidate_of` reads them.
fn class_row(race race: Int, archetype archetype: Int) -> Creature2 {
  let assert Ok(row) =
    creature2.get(
      tables: fixture_tables.shared(),
      id: Creature2Id(look_candidate),
    )
    as "Creature2 11710 is a fixture row"
  creature2.Creature2(
    ..row,
    unit_race_id: race,
    creature2_arche_type_id: archetype,
  )
}

/// The candidate of `class_row` at one spawn of the hostile faction 248, no retail look-mate.
fn class_candidate(race race: Int, archetype archetype: Int) -> Candidate {
  creature_attack_guess.candidate_of(
    name: None,
    creature: class_row(race:, archetype:),
    tables: fixture_tables.shared(),
    kill_named: set.new(),
    named: set.new(),
    summoned: set.new(),
    with_attack_row: set.new(),
    with_any_row: set.new(),
    spawn_factions: dict.from_list([#(look_candidate, [hostile_faction])]),
    retail_by_group: dict.new(),
    factions: creature_faction.none(),
  )
}

pub fn a_prop_jabbit_or_splorg_with_no_guess_judges_no_strike_by_its_class_test() -> Nil {
  use <- owned_test.run(60_000)
  // The class is a function of the Creature2 row: archetype 29, or race 37 or 269 (a prop),
  // 259 (a Jabbit) or 260 (a Splorg); the label is chosen by race first. Creature2 11710
  // (race 69, archetype 25) holds nothing, has no retail look-mate and fights, so it keeps
  // `NoRetailGroupMate` until its race or archetype is a class's. The retail pages list no auto
  // attack for props in 12 of 13 and for Jabbits and Splorgs in 11 of 11 matched creatures.
  let cases = [
    #("archetype 29", 69, 29, Prop, "prop"),
    #("race 37", 37, 25, Prop, "prop"),
    #("race 269", 269, 25, Prop, "prop"),
    #("race 259", 259, 25, Jabbit, "Jabbit"),
    #("race 260", 260, 25, Splorg, "Splorg"),
    #("race 259 and archetype 29", 259, 29, Jabbit, "Jabbit"),
  ]
  list.each(cases, fn(one) {
    let #(name, race, archetype, class, label) = one
    let candidate = class_candidate(race:, archetype:)
    assert candidate.no_strike_class == Some(class)
      as { name <> ": the class is read from the Creature2 row" }
    assert judged(candidate:)
      == creature_attack_guess.Derived(guesses: [], punching: [], no_strike: [
        Punch(creature_id: look_candidate, reason: NoStrike(class:), spawns: 1),
      ])
      as {
        name <> ": judged no strike, in no_strike with its spawn, not punching"
      }
    assert string.contains(
      creature_attack_guess.describe_reason(reason: NoStrike(class:)),
      label,
    )
      as { name <> ": the sentence names the class " <> label }
  })
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: look_candidate,
    with: [#("unitRaceId", Integer(259))],
  )
  assert planned_with(tables:, rows: [], creatures: [
      look_candidate,
      look_candidate,
    ])
    == creature_attack_guess.Derived(guesses: [], punching: [], no_strike: [
      Punch(
        creature_id: look_candidate,
        reason: NoStrike(class: Jabbit),
        spawns: 2,
      ),
    ])
    as "over the tables the plan reads the class from the row and counts the two spawns"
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
  assert no_strike_reasons(
      judged(candidate: classed(candidate(held: NothingHeld))),
    )
    == [NoStrike(class: Prop)]
    as "a class creature that holds nothing and has no look-mate never strikes"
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
        no_strike: [],
      )
      as { "a creature holding a " <> folder <> " is guessed its spells" }
    let classed_derived =
      judged(candidate: classed(candidate(held: weapon(folder:))))
    assert list.map(classed_derived.guesses, fn(guess) { guess.spells })
      == [spells]
      as { "a class creature holding a " <> folder <> " keeps the guess" }
    assert classed_derived.no_strike == []
      as { folder <> ": a guess is not told no strike" }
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
  // A class creature has no attack of its own to name: every weapon that gives no guess
  // leaves it never striking, while the same weapon outside the class keeps its reason above
  // (Jim 2026-12-04: the mixed creatures 17970, 18512 and 56967 never strike).
  list.each(
    [
      "Hammer_2H",
      "Scythe",
      "Spear_2H",
      "Misc_1H",
      "Wrench",
      "Psyblade",
      "Mace",
      "Scepter",
    ],
    fn(folder) {
      let derived = judged(candidate: classed(candidate(held: weapon(folder:))))
      assert no_strike_reasons(derived:) == [NoStrike(class: Prop)]
        as { folder <> " held by a class creature: it never strikes" }
      assert derived.punching == []
        as { folder <> ": and it does not keep a punch" }
    },
  )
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
  let class_derived = fn(factions) {
    judged(
      candidate: Candidate(
        ..classed(candidate(held: NothingHeld)),
        spawn_factions: factions,
      ),
    )
  }
  assert no_strike_reasons(class_derived([hostile_faction]))
    == [NoStrike(class: Prop)]
    as "a class creature at a Hostile faction never strikes"
  assert reason_of(
      candidate: Candidate(
        ..classed(candidate(held: NothingHeld)),
        spawn_factions: [friendly_to_both],
      ),
    )
    == NoPlayerCanAttack
    as "a class creature Friendly to both stays NoPlayerCanAttack (the client refuses the attack, 0x1403ad540)"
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
  let class_spawns = fn(factions) {
    judged(
      candidate: Candidate(
        ..classed(candidate(held: NothingHeld)),
        spawn_factions: factions,
      ),
    )
  }
  assert class_spawns([friendly_to_both, hostile_faction]).no_strike
    == [
      Punch(creature_id: staff_holder, reason: NoStrike(class: Prop), spawns: 2),
    ]
    as "a class creature with one attackable spawn of two never strikes, both spawns counted"
  assert class_spawns([friendly_to_both, friendly_to_both]).punching
    == [
      Punch(creature_id: staff_holder, reason: NoPlayerCanAttack, spawns: 2),
    ]
    as "and with no attackable spawn it keeps NoPlayerCanAttack"
  // The faction the creature_faction table chooses beats the faction of the spawn's row
  // (`creature_faction.chosen_of`): Creature2 27669 is Hostile at 248 and Friendly at 219.
  let tables = fixture_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(staff_holder))
    as "Creature2 27669 is a fixture row"
  let candidate_with = fn(factions) {
    creature_attack_guess.candidate_of(
      name: None,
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

/// The Engineer's bots, which SummonPet effects of the fixture name: the plan reaches them
/// whatever is spawned or named, and says they are summoned.
fn bots_of_the_fixture() -> List(creature_attack_guess.Punch) {
  list.map(
    [42_682, 42_683, 42_684, 42_685, 59_845, 59_846, 59_847, 59_848],
    fn(creature_id) { Punch(creature_id:, reason: Summoned, spawns: 0) },
  )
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
            name: None,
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
  // A class creature keeps the exit that comes first: one that takes no part in combat is no
  // never-striking creature, while one that fights is.
  let standing = classed(candidate(held: NothingHeld))
  assert no_strike_reasons(judged(candidate: standing))
    == [NoStrike(class: Prop)]
    as "a class creature that fights never strikes"
  let lying = Candidate(..standing, fights: False)
  assert judged(candidate: lying)
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [
        Punch(creature_id: staff_holder, reason: TakesNoPartInCombat, spawns: 1),
      ],
      no_strike: [],
    )
    as "one that takes no part in combat keeps TakesNoPartInCombat"
  // Creature2 28256 fights only because a kill objective names it; as a prop that holds
  // nothing (its two-hand sword's guess would win) it never strikes.
  use tables <- fixture_tables.changed(table: "Creature2", id: 28_256, with: [
    #("unitRaceId", Integer(37)),
    #("itemIdDisplayItemRight", Integer(0)),
  ])
  let planned = fn(kills) {
    creature_attack_guess.plan_of_rows(
      names: dict.new(),
      tables:,
      kills:,
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawn_rows: [],
      named: set.from_list([28_256]),
      factions: creature_faction.none(),
    )
  }
  assert planned(set.new())
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [
        Punch(creature_id: 28_256, reason: TakesNoPartInCombat, spawns: 0),
        ..bots_of_the_fixture()
      ],
      no_strike: [],
    )
    as "a prop no kill row names takes no part in combat"
  assert planned(set.from_list([14_676]))
    == creature_attack_guess.Derived(
      guesses: [],
      punching: bots_of_the_fixture(),
      no_strike: [
        Punch(creature_id: 28_256, reason: NoStrike(class: Prop), spawns: 0),
      ],
    )
    as "a prop the kill table's pane names fights, and is neither guessed nor HasRow: it never strikes"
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
      names: dict.new(),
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
  assert judged(candidate: classed(
      Candidate(..candidate(held: NothingHeld), has_own_attack_row: True),
    ))
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [Punch(creature_id: staff_holder, reason: HasRow, spawns: 1)],
      no_strike: [],
    )
    as "a class creature with a row of its own stays HasRow"
  assert no_strike_reasons(
      judged(candidate: classed(candidate(held: NothingHeld))),
    )
    == [NoStrike(class: Prop)]
    as "and without the row it never strikes"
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
  // Over the tables: Creature2 11710 as a Jabbit (race 259), with and without a kind row.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: look_candidate,
    with: [#("unitRaceId", Integer(259))],
  )
  let jabbit_plan = fn(kind_rows) {
    creature_attack_guess.plan(
      names: dict.new(),
      tables:,
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      kind_rows:,
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawns: [#(look_candidate, hostile_faction)],
      factions: creature_faction.none(),
    )
  }
  assert jabbit_plan([]).no_strike
    == [
      Punch(
        creature_id: look_candidate,
        reason: NoStrike(class: Jabbit),
        spawns: 1,
      ),
    ]
    as "a Jabbit with no row never strikes"
  assert jabbit_plan([
      creature_kind.Row(..kind_row, creature_id: look_candidate),
    ])
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [Punch(creature_id: look_candidate, reason: HasRow, spawns: 1)],
      no_strike: [],
    )
    as "the same Jabbit with a kind row of its own stays HasRow"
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
    no_strike: [],
  ) = derived
    as "the refused guess leaves the punch and names the spell"
  assert string.contains(rule, "34062")
    as "the refusal's sentence names the spell too"
  assert creature_attack_guess.guess_rows(derived:) == []
    as "no row reaches the kinds, so the load's start does not fail"
  let classed_derived =
    creature_attack_guess.judge(
      candidates: [
        classed(candidate(held: weapon(folder: "Staff"))),
        classed(
          Candidate(
            ..candidate(held: weapon(folder: "Wrench")),
            creature_id: 901,
          ),
        ),
      ],
      tables:,
    )
  assert list.map(classed_derived.punching, fn(punch) {
      #(punch.creature_id, punch.reason)
    })
    == [#(27_669, GuessRefused(spell4_id: 34_062, rule:))]
    as "a class creature whose guess is refused keeps the refusal: a fault to see, not no strike"
  assert list.map(classed_derived.no_strike, fn(punch) { punch.creature_id })
    == [901]
    as "while a class creature with no guess at all never strikes"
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
      no_strike: [],
    )
    as "three retail creatures of the group hold one set: the creature takes it, marked with the group and the three"
  let assert [guess] =
    judged(candidate: looking(mates: [claws, claws, claws])).guesses
  assert guess.spells == claws
    as "the pure rule gives the same set for the same mates"
  let classed_derived =
    judged(candidate: classed(looking(mates: [claws, claws, claws])))
  assert list.map(classed_derived.guesses, fn(guess) { guess.spells })
    == [claws]
    as "a class creature whose mates all hold one set keeps the guess"
  assert classed_derived.no_strike == [] as "and is not told no strike"
  assert no_strike_reasons(judged(candidate: classed(looking(mates: []))))
    == [NoStrike(class: Prop)]
    as "while the same class creature with no look-mate never strikes"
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
  let classed_derived =
    judged(candidate: classed(looking(mates: [claws, [5649]])))
  assert no_strike_reasons(derived: classed_derived) == [NoStrike(class: Prop)]
    as "a class creature in a group of two sets never strikes (Jim 2026-12-04: 12644)"
  assert classed_derived.punching == [] && classed_derived.guesses == []
    as "and keeps no punch reason"
}

pub fn a_creature_with_no_retail_look_mate_keeps_the_punch_test() -> Nil {
  use <- owned_test.run(60_000)
  // The class is not widened: a creature one race or archetype off a class's is no class
  // creature and keeps the reason it has, while a prop with the same row is told no strike.
  list.each(
    [#(36, 25), #(270, 25), #(258, 25), #(261, 25), #(69, 28), #(69, 30)],
    fn(cells) {
      let neighbour = class_candidate(race: cells.0, archetype: cells.1)
      assert neighbour.no_strike_class == None
        as {
          "race "
          <> int.to_string(cells.0)
          <> " archetype "
          <> int.to_string(cells.1)
          <> " is no class"
        }
      assert reason_of(candidate: neighbour) == NoRetailGroupMate
        as "a neighbour of the class keeps the punch"
    },
  )
  assert no_strike_reasons(
      judged(candidate: class_candidate(race: 37, archetype: 25)),
    )
    == [NoStrike(class: Prop)]
    as "a prop with the same row never strikes"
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
    no_strike: [],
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
    no_strike: [],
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
  // 11061 is a quest giver, which takes no part in combat with no attack row; its three quest
  // columns are set to 0 here so it stays the creature that reaches the look-share reason.
  use tables <- fixture_tables.changed(table: "Creature2", id: 11_061, with: [
    #("questIdGiven00", Integer(0)),
    #("questIdReceive00", Integer(0)),
    #("questIdReceive01", Integer(0)),
  ])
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
      names: dict.new(),
      tables:,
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
  // Class creatures among them: each is in exactly one list, the no-strike ones in the order
  // of the candidates with their spawn counts.
  let class_at = fn(id, factions) {
    Candidate(
      ..classed(candidate(held: NothingHeld)),
      creature_id: id,
      spawn_factions: factions,
    )
  }
  let mixed =
    creature_attack_guess.judge(
      candidates: [
        class_at(903, [248, 248]),
        Candidate(..class_at(902, [248]), summoned_only: True),
        candidate(held: weapon(folder: "Staff")),
        class_at(901, [248]),
        class_at(904, [219]),
        looking(mates: []),
      ],
      tables: fixture_tables.shared(),
    )
  assert mixed.no_strike
    == [
      Punch(creature_id: 903, reason: NoStrike(class: Prop), spawns: 2),
      Punch(creature_id: 901, reason: NoStrike(class: Prop), spawns: 1),
    ]
    as "the no-strike creatures come in the candidates' order, once each, with their spawns"
  assert list.map(mixed.punching, fn(punch) {
      #(punch.creature_id, punch.reason)
    })
    == [
      #(902, Summoned),
      #(904, NoPlayerCanAttack),
      #(look_candidate, NoRetailGroupMate),
    ]
    as "a summoned-only class creature stays Summoned, a Friendly one NoPlayerCanAttack"
  assert list.map(mixed.guesses, fn(guess) { guess.creature_id })
    == [staff_holder]
    as "and the staff holder is guessed: each creature is in one list"
  let lines =
    string.join(
      creature_attack_guess.report(
        derived:,
        kill_named: set.new(),
        class_of: struck_only,
      ),
      "\n",
    )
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
  by_name_support.plan_named(
    tables:,
    named:,
    spawns:,
    table_rows: rows,
    retail_rows: rows,
    names: dict.new(),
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
      no_strike: [],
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
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [
        Punch(creature_id: 14_395, reason: NoPlayerCanAttack, spawns: 0),
      ],
      no_strike: [],
    )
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
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [
        Punch(creature_id: staff_holder, reason: NoPlayerCanAttack, spawns: 2),
      ],
      no_strike: [],
    )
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

pub fn a_quest_giver_with_no_attack_row_is_judged_as_taking_no_part_in_combat_by_the_attack_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 11061, Commander Durek: flags 24592 (bit 0 clear), faction 171 (Hostile to the
  // Dominion), questIdGiven00 3480, and no attack row of its own. The guess reads `fights` as
  // the load does (`candidate_of`), so a creature the load starts out of combat is not guessed
  // an attack that it would never use.
  let tables = fixture_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(quest_giver))
    as "Creature2 11061 is a fixture row"
  let candidate =
    creature_attack_guess.candidate_of(
      name: None,
      creature: row,
      tables:,
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      with_attack_row: set.new(),
      with_any_row: set.new(),
      spawn_factions: dict.from_list([#(quest_giver, [quest_giver_faction])]),
      retail_by_group: dict.new(),
      factions: creature_faction.none(),
    )
  assert !candidate.fights
    as "a quest giver with no attack row takes no part in combat"
  assert reason_of(candidate:) == TakesNoPartInCombat
    as "the verdict is the punch with that reason, not a guessed attack"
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
      names: dict.new(),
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
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [
        Punch(creature_id: staff_holder, reason: TakesNoPartInCombat, spawns: 0),
      ],
      no_strike: [],
    )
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
      names: dict.new(),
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
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [
        Punch(creature_id: 28_256, reason: TakesNoPartInCombat, spawns: 0),
        ..bots_of_the_fixture()
      ],
      no_strike: [],
    )
    as "with no kill row it is reported as taking no part in combat"
  let judged = planned(set.from_list([14_676]), [])
  assert !list.contains(
    judged.punching,
    Punch(creature_id: 28_256, reason: TakesNoPartInCombat, spawns: 0),
  )
    as "with the kill row accepted it is no longer reported as taking no part in combat"
  assert judged
    == creature_attack_guess.Derived(
      guesses: [
        Guess(
          creature_id: 28_256,
          spells: [32_867, 32_868],
          basis: HeldWeapon(creature_attack_guess.TwoHandSword),
          spawns: 0,
          apart: Some(creature_attack_guess.KillNamedUntargetable),
        ),
      ],
      punching: bots_of_the_fixture(),
      no_strike: [],
    )
    as "it is judged: the held two-hand sword's guess, set apart as kill-named and untargetable"
  let with_row =
    list.flat_map([28_256], fn(creature_id) {
      creature_attack_guess.rows_of(creature_id:, spells: claws)
    })
  assert planned(set.from_list([14_676]), with_row).punching
    == [
      Punch(creature_id: 28_256, reason: HasRow, spawns: 0),
      ..bots_of_the_fixture()
    ]
    as "with a retail row it stays HasRow, as before"
  assert planned(set.new(), with_row).punching
    == [
      Punch(creature_id: 28_256, reason: HasRow, spawns: 0),
      ..bots_of_the_fixture()
    ]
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
    == creature_attack_guess.Derived(guesses: [], punching: [], no_strike: [])
    as "a named Turret with no spawn is neither guessed nor counted as punching"
  // A prop that is a Turret is left out the same way; the same prop that is not one never
  // strikes.
  use tables <- fixture_tables.changes(edits: [
    #("Creature2", look_candidate, [#("unitRaceId", Integer(37))]),
  ])
  let prop_named = fn(tables) {
    planned_named(
      tables:,
      named: [look_candidate],
      spawns: [],
      rows: [],
      factions: creature_faction.Factions(
        by_creature: dict.from_list([#(look_candidate, hostile_faction)]),
      ),
    )
  }
  assert prop_named(tables).no_strike
    == [
      Punch(
        creature_id: look_candidate,
        reason: NoStrike(class: Prop),
        spawns: 0,
      ),
    ]
    as "a prop that is no Turret never strikes"
  use tables <- fixture_tables.changes(edits: [
    #("Creature2", look_candidate, [
      #("unitRaceId", Integer(37)),
      #("CreationTypeEnum", Integer(13)),
    ]),
  ])
  assert prop_named(tables)
    == creature_attack_guess.Derived(guesses: [], punching: [], no_strike: [])
    as "a turret-row prop is in none of guesses, punching and no_strike"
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

/// The creature the worthless-row cases stand on: Creature2 18917 (Corporal Bridgewater) holds
/// ItemDisplay 149, a Rifle_2H model, at difficulty 12.
const rifle_holder = 18_917

/// Creature2 30280 (Radiant Sharpshot): flags 697 (bit 0 set, so no player can target it),
/// difficulty 9, holds the same rifle.
const untargetable_rifle_holder = 30_280

/// The auto-attack row the retail import gave a creature: Spell4 7504, whose one damage row
/// (Spell4Effects 13347, base 0, no stat) is worth 0 to every caster.
fn worthless_row(creature_id creature_id: Int) -> creature_auto_attack.Row {
  creature_auto_attack.Row(creature_id:, spell4_id: 7504, order_index: 0)
}

/// The rifle's one shared attack, Spell4 2764.
fn rifle_guess(
  creature_id creature_id: Int,
  spawns spawns: Int,
) -> creature_attack_guess.Guess {
  Guess(
    creature_id:,
    spells: [2764],
    basis: HeldWeapon(creature_attack_guess.Rifle),
    spawns:,
    apart: Some(creature_attack_guess.RowsWorthNothing),
  )
}

pub fn a_row_worth_nothing_is_set_aside_and_the_creature_gets_the_weapon_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  // A creature that holds a Rifle_2H with only a stored row worth 0 is guessed the rifle's spell
  // and carries the variant of its own: it is not `HasRow`, not a creature that holds only a
  // special row, and not punching.
  let derived =
    planned_with(
      tables: fixture_tables.shared(),
      rows: [worthless_row(creature_id: rifle_holder)],
      creatures: [rifle_holder],
    )
  assert derived
    == creature_attack_guess.Derived(
      guesses: [rifle_guess(creature_id: rifle_holder, spawns: 1)],
      punching: [],
      no_strike: [],
    )
    as "the worthless row is set aside and the held rifle's guess stands in its place"
}

pub fn a_creature_with_one_worthless_row_and_one_valid_row_keeps_the_valid_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // The rule sets a row aside, not the creature: the row of Spell4 2764 is worth something, so
  // the creature keeps it and is guessed nothing.
  let rows = [
    worthless_row(creature_id: rifle_holder),
    creature_auto_attack.Row(
      creature_id: rifle_holder,
      spell4_id: 2764,
      order_index: 1,
    ),
  ]
  assert planned_with(tables: fixture_tables.shared(), rows:, creatures: [
      rifle_holder,
    ])
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [Punch(creature_id: rifle_holder, reason: HasRow, spawns: 1)],
      no_strike: [],
    )
    as "the creature stays HasRow with no guess"
  let derived =
    planned_with(tables: fixture_tables.shared(), rows:, creatures: [
      rifle_holder,
    ])
  assert creature_attack_guess.attack_rows(
      stored: rows,
      derived:,
      tables: fixture_tables.shared(),
    )
    == [
      creature_auto_attack.Row(
        creature_id: rifle_holder,
        spell4_id: 2764,
        order_index: 1,
      ),
    ]
    as "only the valid row reaches the kinds: the worthless one is set aside"
}

pub fn a_creature_with_a_worthless_row_and_no_weapon_guess_takes_the_look_share_or_the_punch_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Creature2 11710 holds nothing and stands in look group 28300 with 12487 and 12537, whose
  // stored sets here are the claws' pair: it takes the share, apart.
  let mates =
    list.append(
      creature_attack_guess.rows_of(creature_id: 12_487, spells: claws),
      creature_attack_guess.rows_of(creature_id: 12_537, spells: claws),
    )
  let shared =
    planned_with(
      tables:,
      rows: [worthless_row(creature_id: look_candidate), ..mates],
      creatures: [look_candidate],
    )
  assert shared
    == creature_attack_guess.Derived(
      guesses: [
        Guess(
          creature_id: look_candidate,
          spells: claws,
          basis: LookShare(group_id: look_group, mates: 2),
          spawns: 1,
          apart: Some(creature_attack_guess.RowsWorthNothing),
        ),
      ],
      punching: [],
      no_strike: [],
    )
    as "a creature that holds nothing takes the set its look mates hold"
  // With no look mate it keeps the punch (the default kind's Spell4 5649, which a creature with
  // no row strikes with), counted by its reason, and no stored row of it is left for the kinds.
  let rows = [worthless_row(creature_id: look_candidate)]
  let derived = planned_with(tables:, rows:, creatures: [look_candidate])
  assert derived
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [
        Punch(creature_id: look_candidate, reason: NoRetailGroupMate, spawns: 1),
      ],
      no_strike: [],
    )
    as "no weapon and no look mate: the creature is counted as punching for its reason"
  assert creature_attack_guess.attack_rows(stored: rows, derived:, tables:)
    == []
    as "the worthless row does not reach the kinds, so the punch is what it strikes with"
  assert string.contains(
    string.join(
      creature_attack_guess.report(
        derived:,
        kill_named: set.new(),
        class_of: struck_only,
      ),
      "\n",
    ),
    "still punching, its look group holds no retail creature with attack rows: creatures 1, spawns 1",
  )
    as "the report counts it by its reason"
}

pub fn a_set_of_rows_worth_nothing_is_no_look_share_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Retail mate 12487 holds only the worthless row: no set for 11710 to take, and the group
  // holds no retail creature with attack rows.
  let only_worthless =
    planned_with(
      tables:,
      rows: [worthless_row(creature_id: 12_487)],
      creatures: [look_candidate],
    )
  assert list.map(only_worthless.punching, fn(punch) { punch.reason })
    == [NoRetailGroupMate]
    as "a set worth nothing is no evidence of an attack"
  assert only_worthless.guesses == []
  // A second mate holds the claws' pair: the worthless set does not make the group hold two
  // sets, and the mate count is the one mate's.
  let beside =
    planned_with(
      tables:,
      rows: list.append(
        [worthless_row(creature_id: 12_487)],
        creature_attack_guess.rows_of(creature_id: 12_537, spells: claws),
      ),
      creatures: [look_candidate],
    )
  assert list.map(beside.guesses, fn(guess) { #(guess.spells, guess.basis) })
    == [#(claws, LookShare(group_id: look_group, mates: 1))]
    as "the one valued set is the share"
}

pub fn a_look_share_set_worth_nothing_at_the_takers_difficulty_is_refused_not_guessed_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4 2764 holds row 185022 (caster prerequisite 30526: difficulty at most 6)
  // and row 185030 (30527: difficulty at least 7). Row 185022 is made worth 0, and the two look
  // mates 12487 and 12537 are made difficulty 12, so the set [2764] is worth something at their
  // difficulty (it stays in the retail rows) and nothing at the difficulty 4 of 11710, the
  // creature that would take it.
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Effects", 185_022, [
      #("parameterValue00", planted_table.Float(0.0)),
      #("parameterValue01", planted_table.Float(0.0)),
    ]),
    #("Creature2", 12_487, [#("creature2DifficultyId", Integer(12))]),
    #("Creature2", 12_537, [#("creature2DifficultyId", Integer(12))]),
  ])
  assert !creature_attack.worth_nothing(
    tables:,
    spell4_id: 2764,
    difficulty: 12,
  )
    as "the set is worth something at the mates' difficulty"
  assert creature_attack.worth_nothing(tables:, spell4_id: 2764, difficulty: 4)
    as "the set is worth nothing at the taker's difficulty"
  let derived =
    planned_with(
      tables:,
      rows: list.append(
        creature_attack_guess.rows_of(creature_id: 12_487, spells: [2764]),
        creature_attack_guess.rows_of(creature_id: 12_537, spells: [2764]),
      ),
      creatures: [look_candidate],
    )
  let assert creature_attack_guess.Derived(
    guesses: [],
    punching: [
      Punch(
        creature_id: 11_710,
        reason: GuessRefused(spell4_id: 2764, rule:),
        spawns: 1,
      ),
    ],
    no_strike: [],
  ) = derived
    as "the look share worth 0 to the taker is refused, not guessed"
  assert string.contains(
    rule,
    "2764 of Creature2 11710 gives 0 to every caster",
  )
    as "the refusal's sentence names the spell, the creature and the rule"
}

pub fn an_untargetable_creature_whose_only_row_is_set_aside_is_guessed_and_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let derived =
    planned_with(
      tables:,
      rows: [worthless_row(creature_id: untargetable_rifle_holder)],
      creatures: [untargetable_rifle_holder],
    )
  assert derived
    == creature_attack_guess.Derived(
      guesses: [rifle_guess(creature_id: untargetable_rifle_holder, spawns: 1)],
      punching: [],
      no_strike: [],
    )
    as "judged by its guess, not as taking no part in combat"
  // It fights only because its set-aside row counts as an attack row of its own in the plan,
  // as the guess row does after it (`combatant.fights`).
  let assert Ok(row) =
    creature2.get(tables:, id: Creature2Id(untargetable_rifle_holder))
  assert combatant.untargetable(creature: row)
    as "Creature2 30280 is untargetable"
  assert !combatant.fights(
    kill_named: set.new(),
    has_attack_row: False,
    no_strike: False,
    gives_or_receives_quest: False,
    creature: row,
  )
    as "with no row at all it would not fight"
  assert combatant.fights(
    kill_named: set.new(),
    has_attack_row: True,
    no_strike: False,
    gives_or_receives_quest: False,
    creature: row,
  )
    as "with the guess row it fights"
}

pub fn the_rows_the_kinds_are_taken_from_leave_out_the_set_aside_and_hold_the_guesses_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let valid =
    creature_auto_attack.Row(
      creature_id: staff_holder,
      spell4_id: 5649,
      order_index: 0,
    )
  let stored = [worthless_row(creature_id: rifle_holder), valid]
  let derived =
    planned_with(tables:, rows: stored, creatures: [rifle_holder, staff_holder])
  let taken = creature_attack_guess.attack_rows(stored:, derived:, tables:)
  assert taken == [valid, creature_auto_attack.Row(rifle_holder, 2764, 0)]
    as "the valid stored row, then the guess rows, and no row of Spell4 7504"
  assert !list.any(taken, fn(row) { row.spell4_id == 7504 })
  let assert Ok(kinds) =
    creature_kind.select(
      boss_rows: [],
      rows: [
        creature_kind.Row(
          creature_id: 0,
          respawn_ms: 60_000,
          attack_spell4_id: 5649,
          attack_interval_ms: 1500,
          guard: None,
        ),
      ],
      special_rows: [],
      auto_attack_rows: taken,
      no_strike: set.new(),
      tables:,
    )
    as "the kinds accept the rows"
  assert creature_kind.kind_of(kinds:, creature2_id: rifle_holder).attack_spell4_id
    == id.Spell4Id(2764)
    as "the creature strikes with the rifle's guess"
}

/// The label of the lines the report gives the set-aside creatures.
const set_aside_label = "stored auto attack is worth nothing to every caster"

/// The report's lines that hold `label`.
fn lines_with(lines lines: List(String), label label: String) -> List(String) {
  list.filter(lines, string.contains(_, label))
}

/// The report line of the creatures of one kind of apart, guessed from one basis.
fn apart_line(
  kind kind: String,
  basis basis: String,
  creatures creatures: Int,
  spawns spawns: Int,
) -> String {
  "attack guess, "
  <> kind
  <> ", guessed from "
  <> basis
  <> ", not counted on the basis lines: "
  <> creature_attack_guess.counts(creatures:, spawns:)
}

/// The two report lines of one kind of apart, by the held weapon and by the look share, each
/// with its creatures and spawns.
fn apart_lines(
  kind kind: String,
  held held: #(Int, Int),
  look look: #(Int, Int),
) -> List(String) {
  [
    apart_line(
      kind:,
      basis: "the held weapon",
      creatures: held.0,
      spawns: held.1,
    ),
    apart_line(
      kind:,
      basis: "the look share of the retail record",
      creatures: look.0,
      spawns: look.1,
    ),
  ]
}

/// The kind of apart the set-aside creatures are.
const set_aside_kind =
  "creatures whose stored auto attack is worth nothing to every caster"

pub fn the_report_counts_creatures_set_aside_for_a_worthless_row_apart_by_their_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let creatures = [
    rifle_holder,
    untargetable_rifle_holder,
    untargetable_rifle_holder,
    untargetable_rifle_holder,
    staff_holder,
  ]
  let valid = fn(creature_id) {
    creature_auto_attack.Row(creature_id:, spell4_id: 2764, order_index: 0)
  }
  // Two rifle holders (1 and 3 spawns) with a row worth 0, and a staff holder with a valid row.
  let set_aside =
    planned_with(
      tables:,
      rows: [
        worthless_row(creature_id: rifle_holder),
        worthless_row(creature_id: untargetable_rifle_holder),
        valid(staff_holder),
      ],
      creatures:,
    )
  // The same creatures, the two rifle holders holding a valid row.
  let kept =
    planned_with(
      tables:,
      rows: [
        valid(rifle_holder),
        valid(untargetable_rifle_holder),
        valid(staff_holder),
      ],
      creatures:,
    )
  let report = fn(derived) {
    creature_attack_guess.report(
      derived:,
      kill_named: set.new(),
      class_of: struck_only,
    )
  }
  let after = report(set_aside)
  let before = report(kept)
  assert lines_with(lines: after, label: set_aside_label)
    == apart_lines(kind: set_aside_kind, held: #(2, 4), look: #(0, 0))
    as "one line for each basis: the two creatures and their 4 spawns are guessed by the held weapon"
  assert lines_with(lines: before, label: set_aside_label)
    == apart_lines(kind: set_aside_kind, held: #(0, 0), look: #(0, 0))
    as "a creature that holds a valid row is not on them"
  assert lines_with(lines: after, label: "only a special row")
    == apart_lines(
      kind: "creatures that hold only a special row",
      held: #(0, 0),
      look: #(0, 0),
    )
    as "the two are not under the creatures that hold only a special row"
  let has_row = describe_has_row()
  let has_row_line = fn(creatures, spawns) {
    "attack guess, "
    <> has_row
    <> ": "
    <> creature_attack_guess.counts(creatures:, spawns:)
  }
  assert lines_with(lines: before, label: has_row) == [has_row_line(3, 5)]
    as "with valid rows all three have a row of their own"
  assert lines_with(lines: after, label: has_row) == [has_row_line(1, 1)]
    as "the has-a-row line falls by the two creatures and their 4 spawns"
}

fn describe_has_row() -> String {
  creature_attack_guess.describe_reason(reason: HasRow)
}

pub fn an_untargetable_creature_set_aside_with_no_guess_never_punches_and_the_report_says_so_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Creature2 30280 (untargetable, only a worthless row) made to hold nothing, so no
  // weapon and no look mate gives it a guess. It has no row of its own at run time, so
  // `combatant.fights` is false for it and it never strikes: it is not still punching.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: untargetable_rifle_holder,
    with: [#("itemIdDisplayItemRight", Integer(0))],
  )
  let derived =
    planned_with(
      tables:,
      rows: [worthless_row(creature_id: untargetable_rifle_holder)],
      creatures: [untargetable_rifle_holder],
    )
  assert derived
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [
        Punch(
          creature_id: untargetable_rifle_holder,
          reason: creature_attack_guess.SetAsideNoGuess(NoRetailGroupMate),
          spawns: 1,
        ),
      ],
      no_strike: [],
    )
    as "the untargetable creature that no guess reaches is counted apart from the punching ones"
  let lines =
    creature_attack_guess.report(
      derived:,
      kill_named: set.new(),
      class_of: struck_only,
    )
  assert lines_with(lines:, label: "never punches")
    == [
      "attack guess, never punches, its stored auto attack is worth nothing to every caster and it is untargetable, so it has no attack row: its look group holds no retail creature with attack rows: "
      <> creature_attack_guess.counts(creatures: 1, spawns: 1),
    ]
    as "the report says it never punches"
  assert list.filter(lines_with(lines:, label: "still punching"), fn(line) {
      !string.contains(line, "still punching, class ")
    })
    == []
    as "and no creature is counted as still punching"
}

pub fn the_gaps_text_says_a_stored_auto_attack_worth_nothing_is_set_aside_and_the_creature_guessed_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  let assert [entry] = creature_attack_guess.gaps()
  assert string.contains(
    entry.missing,
    "a stored auto attack that is worth nothing to every caster",
  )
    as "the entry names the rule"
  assert string.contains(
    entry.missing,
    "has no stat parameter with a value and a multiplier of 0, or a base of 0",
  )
    as "the rule's words are damage.gives_nothing's: no stat value, then the multiplier or the base"
  assert string.contains(
    entry.missing,
    "an untargetable creature that no kill objective names has no attack row then and never strikes",
  )
    as "a set-aside creature that no guess reaches does not punch when it is untargetable"
  assert string.contains(entry.missing, "is set aside")
    as "the row is set aside"
  assert string.contains(entry.missing, "takes the guess")
    as "and the creature takes the guess"
  assert string.contains(entry.missing, "marked guess")
    as "the marked-guess wording stays"
}

/// A candidate that holds nothing, has no look-mate and holds this kin.
fn kinned(kin kin: Kin) -> Candidate {
  Candidate(..candidate(held: NothingHeld), kin: Some(kin))
}

/// The one guess a candidate is judged to, or a failure naming what it got instead.
fn guess_of(candidate candidate: Candidate) -> Guess {
  let assert creature_attack_guess.Derived(guesses: [guess], ..) =
    judged(candidate:)
    as "the creature is guessed"
  guess
}

/// The control of an order test: the same creature with nothing before the word is guessed by
/// the word, so the order test fails when the word's step is absent and not only when it wins.
fn assert_word_guesses(kin kin: Kin) -> Nil {
  case guess_of(candidate: kinned(kin)).basis {
    SpeciesWord(_) | TurretRace -> Nil
    HeldWeapon(..) | LookShare(..) ->
      panic as "the creature alone is guessed by its word, not by a weapon or a look share"
  }
}

/// The Spell4 text of each species' attacks, the client's own words (Spell4 6651 "Spider -
/// Auto-Attack #1", 35002 "Spider (Ranged) - Auto-Attack", 7267 "Gronyx - Auto-Attack #1", 6909
/// "Frizlet - Auto-Attack #1", 32651 "Squirg (Ranged) - Auto-Attack #1", 339 "Vind -
/// Auto-Attack #1", 23121 "Turret - Auto-Attack"). The client links no creature to a spell, so
/// the join of a species word to them is a marked guess; the retail record holds
/// the Spider spells for 29 of 37 spiders outside archetype 11, Gronyx 22 of 22, Frizlet 4 of 4,
/// Squirg 7 of 11, and no sample of Vind.
const species_spells = [
  #(Spider, [6651, 6652]),
  #(Gronyx, [7267, 7270]),
  #(Frizlet, [6909, 6910]),
  #(Squirg, [32_651]),
  #(Vind, [339]),
]

pub fn a_species_word_is_found_as_a_whole_word_with_an_optional_plural_in_the_name_or_the_description_test() -> Nil {
  use <- owned_test.run(60_000)
  let name_only = fn(name) {
    creature_attack_guess.species_of(name: Some(name), description: "")
  }
  assert name_only("Singed Vind") == Ok(Vind) as "a word of the name"
  assert name_only("Squirgs") == Ok(Squirg) as "an s makes a plural"
  assert name_only("Spider") == Ok(Spider) as "the name alone"
  assert name_only("Frizlet Gronyx") == Ok(Frizlet)
    as "the first word of the text wins"
  assert creature_attack_guess.species_of(
      name: Some("Venombite"),
      description: "Spider - Deradune",
    )
    == Ok(Spider)
    as "a word of the description when the name holds none"
  assert creature_attack_guess.species_of(
      name: Some("Augmented Spiderling"),
      description: "Spider - Algoroc",
    )
    == Ok(Spider)
    as "6 of the 11 creatures match by description only, as Creature2 51597 does"
  assert name_only("Spiderling") == Error(Nil) as "a longer word is no match"
  assert name_only("Vinda") == Error(Nil) as "nor a word that only starts so"
  assert name_only("Convind") == Error(Nil) as "nor one that only ends so"
  assert name_only("Gronyxes") == Error(Nil) as "only an s is a plural"
  assert name_only("SPIDER") == Ok(Spider) as "case is ignored"
  assert name_only("gronyx's den") == Ok(Gronyx)
    as "a mark between letters ends the word"
  assert name_only("") == Error(Nil) as "an empty text holds none"
  assert creature_attack_guess.species_of(
      name: None,
      description: "Spider - Deradune",
    )
    == Ok(Spider)
    as "a creature with no name text is read from its description alone"
  assert creature_attack_guess.species_of(name: None, description: "")
    == Error(Nil)
    as "and with neither, names none"
  assert creature_attack_guess.species_of(name: Some("Skug"), description: "")
    == Error(Nil)
    as "a text with no species word names none"
}

pub fn a_word_of_a_rejected_family_names_no_species_test() -> Nil {
  use <- owned_test.run(60_000)
  // The retail record rejects these words: Pell reaches 2 of 32 retail creatures that hold the
  // family's spells, Protector 19 of 33, Eldan 53 of 54 with 10 different spells so no one spell,
  // Augmentor 14 of 14 (an attack no species of this list names); Lopp 12 of 12 are creatures no
  // player can attack.
  assert creature_attack_guess.species_of(
      name: Some("Pell Spider"),
      description: "",
    )
    == Ok(Spider)
    as "a rejected word beside a species word does not hide it"
  list.each(
    ["Pell", "Protector", "Eldan", "Augmentor", "Lopp", "Eldan Protector"],
    fn(word) {
      assert creature_attack_guess.species_of(
          name: Some(word),
          description: word,
        )
        == Error(Nil)
        as { word <> " names no species" }
    },
  )
}

pub fn each_species_gives_its_family_spells_in_turn_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(species_spells, fn(one) {
    let #(species, spells) = one
    assert creature_attack_guess.species_spells(species:, archetype: 10)
      == spells
      as "a species gives its spells in turn"
    assert guess_of(candidate: kinned(OfSpecies(species:, archetype: 10)))
      == Guess(
        creature_id: staff_holder,
        spells:,
        basis: SpeciesWord(species),
        spawns: 1,
        apart: None,
      )
      as "a creature of the species with no weapon and no look-mate is guessed them"
  })
}

pub fn an_augmented_spider_of_archetype_11_takes_the_ranged_spider_attack_test() -> Nil {
  use <- owned_test.run(60_000)
  // Jim's yes of 2026-12-04: Augmented Spiders (Creature2 51597 and 51598, race 149, archetype
  // 11) take Spell4 35002, as retail race 149 archetype 11 does (15 of 15 hold 35002, none 6651).
  assert creature_attack_guess.species_spells(species: Spider, archetype: 11)
    == [35_002]
  assert creature_attack_guess.species_spells(species: Spider, archetype: 10)
    == [6651, 6652]
  assert guess_of(candidate: kinned(OfSpecies(species: Spider, archetype: 11))).spells
    == [35_002]
    as "judged, an archetype 11 spider is guessed the ranged spell"
  assert creature_attack_guess.species_spells(species: Gronyx, archetype: 11)
    == [7267, 7270]
    as "the archetype changes only the spider's spells"
}

pub fn a_species_word_creature_with_no_weapon_guess_and_no_look_share_takes_the_species_spell_not_the_punch_test() -> Nil {
  use <- owned_test.run(60_000)
  let kin = OfSpecies(species: Vind, archetype: 10)
  let no_kin = looking(mates: [])
  assert reason_of(candidate: no_kin) == NoRetailGroupMate
    as "before: a creature of no retail look keeps the punch"
  assert guess_of(candidate: Candidate(..no_kin, kin: Some(kin)))
    == Guess(
      creature_id: look_candidate,
      spells: [339],
      basis: SpeciesWord(Vind),
      spawns: 1,
      apart: None,
    )
    as "after: it is guessed the species spell (Creature2 71884 has no retail look)"
  let two_sets = looking(mates: [claws, [5649]])
  assert reason_of(candidate: two_sets) == GroupHoldsSeveralSets
    as "before: a look of two sets keeps the punch"
  assert guess_of(candidate: Candidate(..two_sets, kin: Some(kin))).basis
    == SpeciesWord(Vind)
    as "after: it is guessed the species spell (Creature2 51597 holds two sets)"
  // Over the tables the name's word makes the kin: the plan reads it from `names`.
  let derived =
    creature_attack_guess.plan(
      tables: fixture_tables.shared(),
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawns: [#(look_candidate, hostile_faction)],
      factions: creature_faction.none(),
      names: dict.from_list([#(look_candidate, "Singed Vind")]),
    )
  assert list.map(derived.guesses, fn(guess) { #(guess.spells, guess.basis) })
    == [#([339], SpeciesWord(Vind))]
    as "the plan guesses the creature whose name holds Vind"
}

pub fn a_species_word_creature_with_a_weapon_guess_keeps_the_weapon_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  assert_word_guesses(kin: OfSpecies(species: Spider, archetype: 10))
  let held =
    Candidate(
      ..candidate(held: weapon(folder: "Staff")),
      kin: Some(OfSpecies(species: Spider, archetype: 10)),
    )
  let guess = guess_of(candidate: held)
  assert guess.spells == [34_062] as "the held weapon's attack comes first"
  assert guess.basis == HeldWeapon(creature_attack_guess.Staff)
    as "and its basis"
}

pub fn a_species_word_creature_with_a_look_share_keeps_the_look_share_test() -> Nil {
  use <- owned_test.run(60_000)
  assert_word_guesses(kin: OfSpecies(species: Spider, archetype: 10))
  let shared =
    Candidate(
      ..looking(mates: [claws, claws]),
      kin: Some(OfSpecies(species: Spider, archetype: 10)),
    )
  let guess = guess_of(candidate: shared)
  assert guess.spells == claws as "the look share's set comes before the word"
  assert guess.basis == LookShare(group_id: look_group, mates: 2)
}

pub fn a_species_word_creature_with_a_stored_attack_row_keeps_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Venombite Spider 24057 has spawns and its own row.
  assert_word_guesses(kin: OfSpecies(species: Spider, archetype: 10))
  let own_row =
    Candidate(
      ..kinned(OfSpecies(species: Spider, archetype: 10)),
      has_own_attack_row: True,
    )
  assert judged(candidate: own_row)
    == creature_attack_guess.Derived(
      guesses: [],
      punching: [Punch(creature_id: staff_holder, reason: HasRow, spawns: 1)],
      no_strike: [],
    )
    as "a creature with a row of its own is not guessed"
}

pub fn a_species_word_prop_jabbit_or_splorg_never_strikes_test() -> Nil {
  use <- owned_test.run(60_000)
  // The no-strike class is judged before the word. No creature is both today (0 of 90), so this
  // is the order's only guard.
  assert_word_guesses(kin: OfSpecies(species: Spider, archetype: 10))
  list.each([Prop, Jabbit, Splorg], fn(class) {
    let derived =
      judged(
        candidate: Candidate(
          ..kinned(OfSpecies(species: Spider, archetype: 10)),
          no_strike_class: Some(class),
        ),
      )
    assert derived.guesses == [] as "no guess"
    assert no_strike_reasons(derived) == [NoStrike(class:)]
      as "the creature never strikes"
  })
}

pub fn a_species_word_creature_no_player_can_attack_is_not_guessed_test() -> Nil {
  use <- owned_test.run(60_000)
  // Squirg 28124 and the 12 Lopp creatures have only a faction no player can attack.
  assert_word_guesses(kin: OfSpecies(species: Squirg, archetype: 10))
  assert reason_of(
      candidate: Candidate(
        ..kinned(OfSpecies(species: Squirg, archetype: 10)),
        spawn_factions: [friendly_to_both],
      ),
    )
    == NoPlayerCanAttack
}

pub fn a_species_word_creature_that_takes_no_part_in_combat_or_is_only_summoned_is_not_guessed_test() -> Nil {
  use <- owned_test.run(60_000)
  let kin = OfSpecies(species: Spider, archetype: 10)
  // Spider Cocoon 9702 is a prop that takes no part in combat.
  assert_word_guesses(kin:)
  assert reason_of(candidate: Candidate(..kinned(kin), fights: False))
    == TakesNoPartInCombat
  assert reason_of(candidate: Candidate(..kinned(kin), summoned_only: True))
    == Summoned
    as "Summoned comes before the guess"
}

pub fn an_attackable_turret_of_race_267_and_archetype_13_or_14_takes_the_turret_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  // Retail race 267 archetype 13 and 14 hold Spell4 23121 alone, 9 of 9; Spell4 23121 is
  // "Turret - Auto-Attack", range 20 m.
  list.each([13, 14], fn(archetype) {
    assert guess_of(candidate: kinned(OfTurret(archetype:)))
      == Guess(
        creature_id: staff_holder,
        spells: [23_121],
        basis: TurretRace,
        spawns: 1,
        apart: None,
      )
      as "a turret of archetype 13 or 14 is guessed the turret spell"
  })
}

pub fn a_turret_of_another_archetype_keeps_the_punch_with_a_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  // Retail archetype 30 holds the Guard Turret spell 44283, 5 of 5; no attackable turret is
  // archetype 30, so the rule names no spell for it.
  assert reason_of(candidate: kinned(OfTurret(archetype: 30)))
    == NoTurretSpell(archetype: 30)
  assert string.contains(
    creature_attack_guess.describe_reason(reason: NoTurretSpell(archetype: 30)),
    "30",
  )
    as "the sentence names the archetype"
}

pub fn a_summoned_turret_and_an_inactive_turret_keep_their_reasons_test() -> Nil {
  use <- owned_test.run(60_000)
  // Settler Turret 33597 is only summoned; Inactive turret 18680 has a faction no player can
  // attack.
  let kin = OfTurret(archetype: 13)
  assert_word_guesses(kin:)
  assert reason_of(candidate: Candidate(..kinned(kin), summoned_only: True))
    == Summoned
  assert reason_of(
      candidate: Candidate(..kinned(kin), spawn_factions: [friendly_to_both]),
    )
    == NoPlayerCanAttack
}

pub fn a_species_or_turret_guess_the_load_would_refuse_keeps_the_punch_with_the_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: the damage rows of Spell4 339 and 23121 get a tick time; a periodic damage row is
  // one the attack rule refuses (`creature_attack.evaluated`), as for a weapon guess.
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Effects", 185_015, [#("tickTime", Integer(1500))]),
    #("Spell4Effects", 185_023, [#("tickTime", Integer(1500))]),
    #("Spell4Effects", 185_184, [#("tickTime", Integer(1500))]),
    #("Spell4Effects", 185_201, [#("tickTime", Integer(1500))]),
  ])
  let refused = fn(kin) {
    let derived =
      creature_attack_guess.judge(candidates: [kinned(kin)], tables:)
    assert derived.guesses == [] as "no guess"
    let assert [Punch(reason: GuessRefused(spell4_id:, rule:), ..)] =
      derived.punching
      as "the refused guess leaves the punch and names the spell"
    assert string.contains(rule, int.to_string(spell4_id))
    spell4_id
  }
  assert refused(OfSpecies(species: Vind, archetype: 10)) == 339
  assert refused(OfTurret(archetype: 13)) == 23_121
}

/// The class a report test gives every creature when it does not count by class.
fn struck_only(_creature_id: Int) -> creature_attack_guess.PunchClass {
  creature_attack_guess.StruckOnly
}

/// A stored spawn row of this creature, of this entity type.
fn spawn_row(
  number number: Int,
  creature_id creature_id: Int,
  entity_type entity_type: Int,
) -> spawn.Row {
  spawn.Row(..spawn_support.beast_row(number:), creature_id:, entity_type:)
}

pub fn the_name_ids_are_the_text_ids_of_the_creatures_the_plan_reaches_test() -> Nil {
  use <- owned_test.run(60_000)
  // Fixture Creature2 24066 holds name text 203078, 51597 holds 472907 and 766 holds 4913.
  let ids =
    creature_attack_guess.name_ids(
      tables: fixture_tables.shared(),
      named: set.from_list([51_597]),
      spawn_rows: [
        spawn_row(number: 1, creature_id: 24_066, entity_type: 0),
        spawn_row(number: 2, creature_id: 987_654_321, entity_type: 0),
      ],
    )
  assert dict.get(ids, 24_066) == Ok(203_078)
    as "a creature with a stored NonPlayer spawn"
  assert dict.get(ids, 51_597) == Ok(472_907) as "a creature an objective names"
  assert dict.has_key(ids, 766) == False
    as "a creature with no spawn and no objective is not reached"
  assert dict.has_key(ids, 987_654_321) == False
    as "a spawn of a creature with no Creature2 row has no text id"
}

pub fn a_turret_spawn_row_reaches_no_name_test() -> Nil {
  use <- owned_test.run(60_000)
  // The plan counts a Turret row's creature only when a kind row starts it as a Turret, never
  // as a candidate of its own (`nonplayer_spawns`), so its name is not read.
  let ids =
    creature_attack_guess.name_ids(
      tables: fixture_tables.shared(),
      named: set.new(),
      spawn_rows: [
        spawn_row(number: 1, creature_id: 24_066, entity_type: 13),
        spawn_row(number: 2, creature_id: 51_597, entity_type: 0),
      ],
    )
  assert dict.get(ids, 51_597) == Ok(472_907)
    as "the NonPlayer spawn's creature is reached, with its text id"
  assert dict.has_key(ids, 24_066) == False
    as "the Turret row's creature is not"
}

pub fn a_no_spawn_creature_with_a_by_name_row_keeps_it_over_a_weapon_look_share_or_species_guess_and_is_counted_as_having_a_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // The look group's two retail creatures hold the claws, as in the look-share cases.
  let mates =
    list.flat_map([12_487, 12_537], fn(creature_id) {
      creature_attack_guess.rows_of(creature_id:, spells: claws)
    })
  let page_row = fn(creature_id) {
    creature_attack_guess.rows_of(creature_id:, spells: [5652])
  }
  let no_names = dict.new()
  let vind = dict.from_list([#(look_candidate, "Singed Vind")])
  // Each creature is first planned with no by-name row: its guess is the one named. Then with
  // the row: it holds a row of its own, no guess is made, and the row is the attack.
  let cases = [
    #("the held weapon", claws_holder, [], no_names),
    #("the look share", look_candidate, mates, no_names),
    #("the species word", look_candidate, [], vind),
  ]
  list.each(cases, fn(case_) {
    let #(basis, creature_id, retail, names) = case_
    let before =
      by_name_support.planned(
        named: [creature_id],
        faction: hostile_faction,
        retail:,
        by_name: [],
        names:,
      )
    assert list.map(before.guesses, fn(guess) { guess.creature_id })
      == [creature_id]
      as { "with no row the creature is guessed by " <> basis }
    let rows = page_row(creature_id)
    let after =
      by_name_support.planned(
        named: [creature_id],
        faction: hostile_faction,
        retail:,
        by_name: rows,
        names:,
      )
    assert after
      == creature_attack_guess.Derived(
        guesses: [],
        punching: [Punch(creature_id:, reason: HasRow, spawns: 0)],
        no_strike: [],
      )
      as {
        "with a by-name row it is not guessed by " <> basis <> ", and has a row"
      }
    assert creature_attack_guess.attack_rows(
        stored: list.append(retail, rows),
        derived: after,
        tables:,
      )
      == list.append(retail, rows)
      as {
        "the attack the load selects is the page's row, not the guess by "
        <> basis
      }
  })
  // One plan of three creatures: two with a by-name row, one with none that is still guessed.
  let derived =
    by_name_support.planned(
      named: [look_candidate, claws_holder, staff_holder],
      faction: hostile_faction,
      retail: mates,
      by_name: list.append(page_row(look_candidate), page_row(claws_holder)),
      names: no_names,
    )
  assert list.map(derived.guesses, fn(guess) { guess.creature_id })
    == [staff_holder]
    as "the creature with no row still gets its guess"
  assert creature_attack_guess.by_name_report(
      derived:,
      by_name: set.from_list([look_candidate, claws_holder]),
    )
    == [by_name_support.line(creatures: 2, spawns: 0)]
    as "the two that hold a by-name row are counted apart, with no spawn"
  assert creature_attack_guess.by_name_report(
      derived:,
      by_name: set.from_list([staff_holder]),
    )
    == [by_name_support.line(creatures: 0, spawns: 0)]
    as "a creature in the set that holds no row judged HasRow is not counted"
}

/// The Crystal Guardian (Creature2 11925, faction 311, no weapon) judged over the fixture
/// tables with these stored retail rows, standing at one hostile spawn.
fn guardian_planned_with(
  rows rows: List(creature_auto_attack.Row),
) -> creature_attack_guess.Derived {
  planned_with(tables: fixture_tables.shared(), rows:, creatures: [11_925])
}

pub fn a_creature_with_no_client_attack_link_punches_only_after_weapon_species_and_look_share_find_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 11925 (Crystal Guardian - Northern Wilds - Tank [NW-CBC], difficulty 4,
  // archetype 6, display group 25523) has no attack in the client's tables. Searched at
  // the client's tables (all 384, by a column scan for creature-id columns, 40 tables):
  // - Creature2: spell4IdActivate00 to 03 are 0 (they are activate spells, not attacks),
  //   itemIdDisplayItemRight is 0, so it holds no weapon; Creature2Action rows of its
  //   action set 13 are state 0, event 0, action 0, the birth only.
  // - Creature2OverrideProperties 2812 sets its property 36 to 400.0 (Support Rating), no
  //   spell. LootSpell, Spell4Base.creature2IdPositionalAoe, PathSoldierActivate,
  //   PathSoldierSWAT and PathSoldierAssassinate hold no row for 11925.
  // - Creature2DisplayGroupEntry of group 25523 gives display info 22936, a look and no
  //   spell. Creature2 rows of group 25523 are 11711 (Living Aquaplasm), 11924 ([PROTOTYPE]
  //   Frostbite) and 11925.
  // - Spell4 text names "Crystal Guardian - Ground Slam - Northern Wilds Adv [M]" (45347),
  //   "Rock Swipe Base" (45348) and "Rock Swipe Proxy" (45349) but no table joins a creature
  //   to them: a name match, no link.
  // So the weapon step finds nothing (no weapon), the species word finds nothing, and the
  // look share finds nothing while no look-mate holds a stored retail set. Only then does
  // the creature keep the default punch (Spell4 5649), the server's marked guess.
  let none_found = guardian_planned_with(rows: [])
  assert none_found.guesses == [] as "no step found an attack"
  assert none_found.punching
    == [Punch(creature_id: 11_925, reason: NoRetailGroupMate, spawns: 1)]
    as "the default punch is kept, for the reason the look share found no mate"
  assert creature_attack_guess.describe_reason(reason: NoRetailGroupMate) != ""
    as "and the reason is told, so the punch is a marked guess"
  // The fixture holds none of the group's other rows (11711 and 11924), so the look share is
  // tried on the candidate built from the real row of 11925 with two retail mates of its
  // group that hold the pair the retail records give the Gronyx (Spell4 7267 and 7270,
  // "Gronyx Auto-Attack #1" and "#2", range 5, no cast time).
  let gronyx = [7267, 7270]
  let assert Ok(row) =
    creature2.get(tables: fixture_tables.shared(), id: Creature2Id(11_925))
    as "Creature2 11925 is a fixture row"
  let shared =
    judged(candidate: creature_attack_guess.candidate_of(
      name: None,
      creature: row,
      tables: fixture_tables.shared(),
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      with_attack_row: set.new(),
      with_any_row: set.new(),
      spawn_factions: dict.from_list([#(11_925, [hostile_faction])]),
      retail_by_group: dict.from_list([
        #(25_523, [#(11_711, gronyx), #(11_924, gronyx)]),
      ]),
      factions: creature_faction.none(),
    ))
  assert shared.punching == []
    as {
      "a look-mate set found first beats the punch: "
      <> string.inspect(shared.punching)
    }
  assert list.map(shared.guesses, fn(guess) { guess.spells }) == [gronyx]
}
