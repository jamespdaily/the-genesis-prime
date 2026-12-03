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
import genesis_prime/shared/creature/creature_attack_guess.{
  type Candidate, type Held, type Reason, Candidate, GuessRefused, Guess,
  HammerScytheSpear, HasRow, Held, HeldWeapon, NoDisplayRowFor,
  NoPlayerCanAttack, NoSharedAttack, NoWeapon, NotAWeapon, NothingHeld, Punch,
  TakesNoPartInCombat,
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
    own_faction: hostile_faction,
    held:,
    fights: True,
    has_own_attack_row: False,
    spawn_factions: [hostile_faction],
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
  assert reason_of(candidate: candidate(held: Held(item_slot_id: 43, model: "")))
    == NotAWeapon
    as "a right-hand item whose Item2Type slot is not 20 is no weapon"
  assert reason_of(candidate: candidate(held: NothingHeld)) == NoWeapon
    as "no right-hand item"
  assert reason_of(
      candidate: candidate(
        held: creature_attack_guess.NoDisplayRow(display_id: 99),
      ),
    )
    == NoDisplayRowFor(display_id: 99)
    as "a right-hand item whose ItemDisplay row the table lacks is no signal"
  let sentences =
    list.map(
      [
        HammerScytheSpear(folder: "Scythe"),
        NoSharedAttack(folder: Some("Mace")),
        NotAWeapon,
        NoWeapon,
      ],
      fn(reason) { creature_attack_guess.describe_reason(reason:) },
    )
  assert list.unique(sentences) == sentences
    as "each reason has a sentence of its own"
  assert list.zip(
      list.map(sentences, string.lowercase),
      ["scythe", "mace", "not a weapon", "no weapon"],
    )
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
      with_attack_row: set.new(),
      with_any_row: set.new(),
      spawn_factions: dict.from_list([#(staff_holder, [248, 248])]),
      factions:,
    )
  }
  let unchosen = candidate_with(creature_faction.none())
  assert unchosen.spawn_factions == [248, 248] && unchosen.own_faction == 248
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
  assert chosen.spawn_factions == [219, 219] && chosen.own_faction == 219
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
            with_attack_row: set.new(),
            with_any_row: set.new(),
            spawn_factions: dict.from_list([#(staff_holder, [hostile_faction])]),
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
      kind_rows:,
      special_rows:,
      auto_attack_rows:,
      spawns: [#(staff_holder, hostile_faction)],
      factions: creature_faction.none(),
    )
  }
  let kept = fn(derived: creature_attack_guess.Derived) {
    assert derived.guesses == [] as "no guess"
    list.map(derived.punching, fn(punch) { punch.reason })
  }
  assert kept(
      plan(
        [],
        [],
        [
          creature_auto_attack.Row(
            creature_id: staff_holder,
            spell4_id: 5649,
            order_index: 0,
          ),
        ],
      ),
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

pub fn every_creature_is_guessed_or_counted_once_by_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  // Fixture creatures with their own faction: 27669 holds a staff (248, two spawns), 24176
  // claws (218), 24691 a rifle (218), 11950 pistols (170), 14395 a rifle but is Friendly to
  // both (219), 11061 holds nothing (171) and 30233 holds a Sword_1Hand whose Item2Type slot
  // is 43 (1017).
  let spawns = [
    #(27_669, 248),
    #(27_669, 248),
    #(24_176, 218),
    #(24_691, 218),
    #(11_950, 170),
    #(14_395, 219),
    #(11_061, 171),
    #(30_233, 1017),
  ]
  let derived =
    creature_attack_guess.plan(
      tables: fixture_tables.shared(),
      kill_named: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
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
  let spawn_total =
    list.fold(derived.guesses, 0, fn(sum, guess) { sum + guess.spawns })
    + list.fold(derived.punching, 0, fn(sum, punch) { sum + punch.spawns })
  assert spawn_total == list.length(spawns) as "the spawns add up too"
  assert list.contains(guessed, staff_holder) as "the staff holder is guessed"
  assert list.contains(punching, 14_395)
    as "the rifle holder Friendly to both punches"
  assert list.map(derived.punching, fn(punch) { punch.reason })
    |> list.contains(NotAWeapon)
    as "the slot 43 Sword_1Hand holder punches as no weapon"
  let lines = string.join(creature_attack_guess.report(derived:), "\n")
  list.each(derived.punching, fn(punch) {
    assert string.contains(
        lines,
        creature_attack_guess.describe_reason(reason: punch.reason),
      )
      as "each reason is a line of the report"
  })
}
