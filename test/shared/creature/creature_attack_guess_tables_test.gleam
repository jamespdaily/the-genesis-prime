//// The attack a creature with no attack row of its own is guessed
//// (`genesis_prime/shared/creature/creature_attack_guess`), checked on the client's real tables.
//// Expected values come from these places.
//// - The client's Spell4 `description` names each shared attack by weapon family and number
////   ("[AUTO-ATTACK](ct) Humanoid Shared 2H Staff - Auto-Attack - Tier 1" is Spell4 34062);
////   a pair is "#1" and "#2", the 1H Sword's one spell is "#1", and the rifle's and the
////   staff's one spell has no number. The client links no
////   weapon to a spell, so the join is a marked guess (issue 1740).
//// - A creature's weapon is the ItemDisplay `objectModel` of `Creature2.itemIdDisplayItemRight`
////   whose Item2Type `itemSlotId` is 20; the folder after `Weapon` in its path is the family.
//// - A guess the load takes is a spell `creature_attack.loadable` reads at the creature's
////   difficulty (the load's refusal of an auto-attack row, `creature_auto_attack.refusal_of`).
//// Skipped where the client's tables are not on the machine.

import genesis_prime/character/quest/kill_objective
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, Item2TypeId, ItemDisplayId, Spell4Id,
}
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/item_display
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/world/combatant
import genesis_prime/map/objective_spawn
import genesis_prime/shared/creature/creature_attack_guess.{
  Claws, OneHandSword, Pistols, Rifle, ShockPaddles, Staff, TwoHandSword,
}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/content_support
import tools/owned_test
import unitest

/// Every family, the words of its Spell4 text and whether its spells are numbered.
const families = [
  #(OneHandSword, "1H Sword", True),
  #(TwoHandSword, "2H Sword", True),
  #(Pistols, "Pistols", True),
  #(Rifle, "Rifle", False),
  #(Claws, "Claws", True),
  #(Staff, "2H Staff", False),
  #(ShockPaddles, "Shock Paddles", True),
]

/// The weapon folders with no shared attack, which the rule names in a reason.
const folders_without_a_shared_attack = [
  "Hammer_2H", "Scythe", "Spear_2H", "Misc_1H", "Wrench", "Psyblade", "Mace",
  "Scepter",
]

pub fn each_family_spell_is_a_client_spell_whose_text_names_its_family_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let spells =
    list.flat_map(families, fn(family) {
      let #(kind, words, numbered) = family
      let spells = creature_attack_guess.spells_of(family: kind)
      assert spells != [] as { words <> " has shared attacks" }
      list.index_map(spells, fn(spell4_id, index) {
        let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell4_id))
          as {
            "Spell4 "
            <> int.to_string(spell4_id)
            <> " of "
            <> words
            <> " is a client spell"
          }
        assert string.contains(row.description, "Humanoid Shared " <> words)
          as { "Spell4 " <> int.to_string(spell4_id) <> " names " <> words }
        assert string.contains(row.description, "[AUTO-ATTACK]")
          as { "Spell4 " <> int.to_string(spell4_id) <> " is an auto-attack" }
        let number = "Auto-Attack #" <> int.to_string(index + 1)
        assert string.contains(row.description, number) == numbered
          as {
            "Spell4 "
            <> int.to_string(spell4_id)
            <> case numbered {
              True -> " is numbered " <> number
              False -> " has no number"
            }
          }
        spell4_id
      })
    })
  assert list.length(spells) == 11
    && list.length(list.unique(spells)) == list.length(spells)
    as "the seven families hold 11 distinct spells: one each for the 1H sword, the rifle and the staff, two each for the others"
}

/// The folder of the weapon a creature holds in its right hand, or `Error(Nil)` for one that
/// holds none or whose item is not a weapon (Item2Type slot 20).
fn weapon_folder_of(
  tables tables: table_store.Tables,
  creature creature: creature2.Creature2,
) -> Result(option.Option(String), Nil) {
  case creature.item_id_display_item_right {
    0 -> Error(Nil)
    display_id ->
      case item_display.get(tables:, id: ItemDisplayId(display_id)) {
        Error(Nil) -> Error(Nil)
        Ok(display) ->
          case item2_type.get(tables:, id: Item2TypeId(display.item2_type_id)) {
            Ok(kind) if kind.item_slot_id == 20 ->
              Ok(creature_attack_guess.folder_of(model: display.object_model))
            Ok(..) | Error(Nil) -> Error(Nil)
          }
      }
  }
}

pub fn each_weapon_folder_a_creature_holds_is_a_family_or_a_listed_gap_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let folders =
    creature2.all(tables)
    |> list.filter_map(fn(creature) { weapon_folder_of(tables:, creature:) })
    |> list.unique
  let named =
    list.filter_map(folders, fn(folder) { option.to_result(folder, Nil) })
  let unknown =
    list.filter(named, fn(folder) {
      creature_attack_guess.family_of_folder(folder:) == Error(Nil)
      && !list.contains(folders_without_a_shared_attack, folder)
    })
  assert unknown == []
    as "every weapon folder a creature holds is a family or a named folder with no shared attack"
  assert list.contains(named, "Staff") && list.contains(named, "Sword_2Hand")
    as "the creatures hold staves and two-handed swords, which the rule reads from the model path"
  list.each(
    list.filter(named, fn(folder) {
      list.contains(folders_without_a_shared_attack, folder)
    }),
    fn(folder) {
      assert creature_attack_guess.family_of_folder(folder:) == Error(Nil)
        as { folder <> " is a folder with no shared attack" }
    },
  )
}

pub fn every_guess_the_tables_give_loads_for_the_creatures_it_goes_to_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Every creature with one spawn at its own faction, no row of any kind and no kill objective.
  let spawns =
    list.map(creature2.all(tables), fn(creature) {
      #(creature.id, creature.faction_id)
    })
  let derived =
    creature_attack_guess.plan(
      tables:,
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawns:,
      factions: creature_faction.none(),
    )
  assert derived.guesses != []
    as "the real tables give some creature a held-weapon guess"
  // A guess the creature cannot strike with is moved to the punching list as
  // `GuessRefused`, so a guess that stays has already loaded at its difficulty.
  list.each(derived.punching, fn(punched) {
    case punched.reason {
      creature_attack_guess.GuessRefused(spell4_id:, rule:) ->
        panic as {
          "Creature2 "
          <> int.to_string(punched.creature_id)
          <> " has its guessed Spell4 "
          <> int.to_string(spell4_id)
          <> " refused: "
          <> rule
        }
      _ -> Nil
    }
  })
  assert list.length(derived.guesses)
    + list.length(derived.punching)
    + list.length(derived.no_strike)
    == list.length(list.unique(list.map(spawns, fn(spawn) { spawn.0 })))
    as "every creature is guessed or counted"
  // A creature judged to never strike goes to the kinds by its Creature2 id, which the client
  // holds a row for, and the kinds take the set.
  assert derived.no_strike != []
    as "the real tables hold props, Jabbits and Splorgs that never strike"
  list.each(derived.no_strike, fn(punch) {
    assert result.is_ok(creature2.get(tables, Creature2Id(punch.creature_id)))
      as {
        "no-strike Creature2 "
        <> int.to_string(punch.creature_id)
        <> " has a row"
      }
  })
  let assert Ok(kinds) =
    creature_kind.select(
      rows: [
        creature_kind.Row(
          creature_id: 0,
          respawn_ms: 60_000,
          attack_spell4_id: 5649,
          attack_interval_ms: 1500,
          guard: option.None,
        ),
      ],
      special_rows: [],
      auto_attack_rows: [],
      no_strike: creature_attack_guess.no_strike_ids(derived:),
      tables:,
    )
    as "the kinds take every no-strike id the tables give"
  assert list.all(derived.no_strike, fn(punch) {
    creature_kind.never_strikes(kinds:, creature2_id: punch.creature_id)
  })
    as "and answer each as a creature that never strikes"
}

pub fn no_creature_of_the_no_strike_class_fights_on_sight_over_the_clients_tables_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // The fight-on-sight class is the kill-named, targetable creatures of faction 219. A creature
  // the plan judges to never strike is none of them, nor one of the four it leaves out: the two
  // stay apart over the real rows. The plan judges every creature at one spawn of its own
  // faction, with the kill rows the migrations hold.
  let kills = content_support.objective_ids(table: kill_objective.table)
  let kill_named = combatant.kill_named(tables:, kills:)
  let class = combatant.class_of(tables:, kills:, has_override: fn(_) { False })
  let derived =
    creature_attack_guess.plan(
      tables:,
      kill_named:,
      named: kill_named,
      summoned: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawns: list.map(creature2.all(tables), fn(creature) {
        #(creature.id, creature.faction_id)
      }),
      factions: creature_faction.none(),
    )
  assert derived.no_strike != []
    as "the client's rows hold props, Jabbits and Splorgs that never strike"
  let fighting_on_sight =
    set.from_list(list.append(class.fighting, class.left_out_by_activate_spell))
  assert fighting_on_sight != set.new()
    as "the fight-on-sight class is not empty"
  let overlap =
    list.filter(derived.no_strike, fn(punch) {
      set.contains(fighting_on_sight, punch.creature_id)
    })
  assert list.map(overlap, fn(punch) { punch.creature_id }) == []
    as "no creature that never strikes fights on sight or is left out of it"
  // The measured members the live check and the kill-named cases stand on.
  let class_of = fn(creature_id) {
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
      as "the creature has a Creature2 row"
    creature_attack_guess.no_strike_class_of(creature:)
  }
  assert class_of(65_448) == option.Some(creature_attack_guess.Jabbit)
    as "Creature2 65448 is a Jabbit"
  assert class_of(38_057) == option.Some(creature_attack_guess.Prop)
    as "Creature2 38057, a kill-target prop, is a prop"
  assert list.any(derived.no_strike, fn(punch) {
    set.contains(kill_named, punch.creature_id)
  })
    as "a kill-named creature is among those that never strike"
}

pub fn the_named_creatures_set_matches_the_client_tables_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // The kill objectives of types 2, 8 and 16 name 2,945 Creature2 ids; the kill table (the
  // type 5 objectives of the migrated database's kill_objective set) and the click table add
  // their pane groups' and linked creatures; a SummonPet effect names 67 more (measured on
  // the client's tables on 2026-12-03).
  let kill_named = combatant.kill_named(tables:, kills: set.new())
  assert set.size(kill_named) == 2945
    as "the kill objectives of types 2, 8 and 16 name 2945 creatures"
  let named =
    objective_spawn.named_creatures(
      tables:,
      kills: content_support.objective_ids(table: kill_objective.table),
      clicks: content_support.objective_ids(table: "click_objective"),
    )
  let unnamed =
    set.to_list(kill_named)
    |> list.filter(fn(creature) { !set.contains(named, creature) })
  assert unnamed == []
    as "every creature a kill objective names is in the named set, so the guess judges it"
  let summoned = creature_attack_guess.summoned_creatures(tables:)
  assert set.size(summoned) == 67
    as "a SummonPet effect names 67 creatures the client holds a row for"
  assert list.all(set.to_list(summoned), fn(creature) {
    list.any(creature2.all(tables), fn(row) { row.id == creature })
  })
    as "each of them has a Creature2 row"
}

/// The 11 creatures the kill table's type 5 rows add to the kill set through their reward
/// panes (measured on the client's tables and the migrated kill rows on 2026-12-04).
const pane_creatures = [
  9633, 9634, 15_756, 23_427, 23_588, 23_589, 26_037, 28_256, 29_639, 33_767,
  61_532,
]

/// The kill table's QuestObjective ids the migrated database holds.
const kill_table = [8010, 8281, 8537, 8866, 8867, 9252, 14_676, 14_681, 15_996]

pub fn kill_named_reads_the_kill_table_pane_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let kills = content_support.objective_ids(table: kill_objective.table)
  assert list.sort(set.to_list(kills), int.compare) == kill_table
    as "the 9 type 5 kill rows the migrations hold"
  let without = combatant.kill_named(tables:, kills: set.new())
  let with = combatant.kill_named(tables:, kills:)
  assert set.size(without) == 2945 as "types 2, 8 and 16 name 2945 creatures"
  assert set.size(with) == 2956 as "the panes of the 9 kill rows add 11: 2956"
  assert list.sort(set.to_list(set.difference(with, without)), int.compare)
    == pane_creatures
    as "the added creatures are the 11 the panes of TargetGroups 2451, 2539, 5256, 7021, 5243 and 6336 name that no type 2, 8 or 16 objective names"
  assert set.is_subset(without, with) as "nothing is taken out"
}

pub fn the_kill_table_does_not_change_the_other_ten_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let others = list.filter(pane_creatures, fn(id) { id != 28_256 })
  assert list.length(others) == 10
  let kills = content_support.objective_ids(table: kill_objective.table)
  let without = combatant.kill_named(tables:, kills: set.new())
  let with = combatant.kill_named(tables:, kills:)
  list.each(others, fn(creature_id) {
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
      as "the creature has a Creature2 row"
    let fights = fn(kill_named) {
      combatant.fights(
        kill_named:,
        has_attack_row: False,
        no_strike: False,
        creature:,
      )
    }
    assert fights(with) == fights(without)
      as { "fights, creature " <> int.to_string(creature_id) }
    assert fights(with) as "all ten fight today, so the pane changes none"
    let on_sight = fn(kill_named) {
      combatant.fights_on_sight(kill_named:, has_override: False, creature:)
    }
    assert on_sight(with) == on_sight(without)
      as { "fights_on_sight, creature " <> int.to_string(creature_id) }
  })
  let plan = fn(kills) {
    let derived =
      creature_attack_guess.plan_of_rows(
        tables:,
        kills:,
        kind_rows: [],
        special_rows: [],
        auto_attack_rows: [],
        retail_rows: [],
        spawn_rows: [],
        named: set.from_list(others),
        factions: creature_faction.none(),
      )
    #(
      list.filter(derived.guesses, fn(guess) {
        list.contains(others, guess.creature_id)
      }),
      list.filter(derived.punching, fn(punch) {
        list.contains(others, punch.creature_id)
      }),
    )
  }
  assert plan(kills) == plan(set.new())
    as "the attack guess judges each of the ten as it did"
}
