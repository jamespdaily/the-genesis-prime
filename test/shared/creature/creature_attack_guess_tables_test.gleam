//// The attack a creature with no attack row of its own is guessed
//// (`genesis_prime/shared/creature/creature_attack_guess`), checked on the client's real tables.
//// Expected values come from these places.
//// - The client's Spell4 `description` names each shared attack by weapon family and number
////   ("[AUTO-ATTACK](ct) Humanoid Shared 2H Staff - Auto-Attack - Tier 1" is Spell4 34062);
////   a pair is "#1" and "#2", the 1H Sword's one spell is "#1", and the rifle's and the
////   staff's one spell has no number. The client links no
////   weapon to a spell, so the join is a marked guess.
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
import genesis_prime/shared/combat/damage
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_attack_guess.{
  Claws, Frizlet, Gronyx, Guess, HasRow, HeldWeapon, OneHandSword, Pistols,
  Rifle, ShockPaddles, SpeciesWord, Spider, Squirg, Staff, TurretRace,
  TwoHandSword, Vind,
}
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special
import gleam/dict
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/content_support
import support/whole_data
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
  use <- owned_test.run(60_000)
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
  use <- owned_test.run(60_000)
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
  use <- owned_test.run(60_000)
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
      names: dict.new(),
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
      boss_rows: [],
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
  use <- owned_test.run(60_000)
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
      names: dict.new(),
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
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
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
      stored: [],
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

/// The 42 creatures the kill table's type 5 rows add to the kill set through their reward
/// panes (measured on the client's tables and the migrated kill rows on 2027-01-01; 31856
/// comes with objective 8249's row, and 30 with TargetGroup 12709 of the rows 14232 and
/// 14583).
const pane_creatures = [
  9633, 9634, 15_756, 23_427, 23_588, 23_589, 26_037, 28_256, 29_639, 31_856,
  33_767, 37_966, 37_969, 38_295, 38_297, 46_330, 46_356, 46_360, 46_424, 46_425,
  46_549, 46_556, 46_557, 46_558, 46_561, 47_296, 47_297, 49_543, 53_107, 53_112,
  56_129, 56_130, 56_133, 58_372, 58_373, 58_557, 58_674, 61_532, 62_132, 62_133,
  62_136, 62_183,
]

/// The kill table's QuestObjective ids the migrated database holds.
const kill_table = [
  8010, 8249, 8281, 8537, 8866, 8867, 9252, 14_232, 14_583, 14_676, 14_681,
  15_996,
]

pub fn kill_named_reads_the_kill_table_pane_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let kills = content_support.objective_ids(table: kill_objective.table)
  assert list.sort(set.to_list(kills), int.compare) == kill_table
    as "the 12 type 5 kill rows the migrations hold"
  let without = combatant.kill_named(tables:, kills: set.new())
  let with = combatant.kill_named(tables:, kills:)
  assert set.size(without) == 2945 as "types 2, 8 and 16 name 2945 creatures"
  assert set.size(with) == 2987 as "the panes of the 12 kill rows add 42: 2987"
  assert list.sort(set.to_list(set.difference(with, without)), int.compare)
    == pane_creatures
    as "the added creatures are the 42 the panes of TargetGroups 2451, 2539, 5256, 7021, 5243, 6336, 7577 and 12709 name that no type 2, 8 or 16 objective names"
  assert set.is_subset(without, with) as "nothing is taken out"
}

pub fn the_kill_table_does_not_change_the_other_pane_creatures_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // 31856 is apart: it does not fight without the pane, the assert after the loop.
  let others =
    list.filter(pane_creatures, fn(id) { id != 28_256 && id != 31_856 })
  assert list.length(others) == 40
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
        gives_or_receives_quest: False,
        creature:,
      )
    }
    assert fights(with) == fights(without)
      as { "fights, creature " <> int.to_string(creature_id) }
    assert fights(with) as "all forty fight today, so the pane changes none"
    let on_sight = fn(kill_named) {
      combatant.fights_on_sight(kill_named:, has_override: False, creature:)
    }
    assert on_sight(with) == on_sight(without)
      as { "fights_on_sight, creature " <> int.to_string(creature_id) }
  })
  // Creature2 31856 (Warbot Fuel, CreationTypeEnum 10) is in the pane of objective 8249's
  // row. It fights only as a kill-named creature. The world database stores it as a static
  // object (entity type 10), which the server never puts in a fight.
  let assert Ok(fuel) = creature2.get(tables, Creature2Id(31_856))
    as "the creature has a Creature2 row"
  assert list.map([without, with], fn(kill_named) {
      combatant.fights(
        kill_named:,
        has_attack_row: False,
        no_strike: False,
        gives_or_receives_quest: False,
        creature: fuel,
      )
    })
    == [False, True]
    as "the pane alone names the fuel as fighting"
  let plan = fn(kills) {
    let derived =
      creature_attack_guess.plan_of_rows(
        names: dict.new(),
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

/// The difficulty of a Creature2 row of the client's tables.
fn difficulty_of(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Int {
  let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
    as "the creature has a Creature2 row"
  creature.creature2_difficulty_id
}

pub fn no_guess_the_real_tables_give_is_worth_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert creature_attack.worth_nothing(tables:, spell4_id: 7504, difficulty: 12)
    as "the check sees a spell worth 0: Spell4 7504 at difficulty 12"
  let difficulties =
    creature2.all(tables)
    |> list.map(fn(creature) { creature.creature2_difficulty_id })
    |> list.unique
  // The shared attack of every weapon family and the punch (the default kind's Spell4 5649),
  // at every difficulty a Creature2 row holds.
  let fixed =
    list.flat_map(families, fn(family) {
      creature_attack_guess.spells_of(family: family.0)
    })
    |> list.append([5649])
  list.each(fixed, fn(spell4_id) {
    list.each(difficulties, fn(difficulty) {
      assert !creature_attack.worth_nothing(tables:, spell4_id:, difficulty:)
        as {
          "Spell4 "
          <> int.to_string(spell4_id)
          <> " is worth 0 at difficulty "
          <> int.to_string(difficulty)
        }
    })
  })
  // Each guess the plan gives, at its creature's difficulty: every creature at one spawn of its
  // own faction with no stored row, so every guess here is a held weapon's. A look-share set is
  // kept at its retail mates' difficulty and judged at the taker's: `first_refused` refuses one
  // worth 0 there (`a_look_share_set_worth_nothing_at_the_takers_difficulty_is_refused_not_guessed_test`),
  // and the stored retail rows of the measure database give none (0 of 573 look-share guesses
  // measured on genesis_1762_measure on 2026-12-04).
  let derived =
    creature_attack_guess.plan(
      names: dict.new(),
      tables:,
      kill_named: set.new(),
      named: set.new(),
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
  assert derived.guesses != [] as "the plan gives guesses"
  list.each(derived.guesses, fn(guess) {
    let difficulty = difficulty_of(tables:, creature_id: guess.creature_id)
    list.each(guess.spells, fn(spell4_id) {
      assert !creature_attack.worth_nothing(tables:, spell4_id:, difficulty:)
        as {
          "the guess Spell4 "
          <> int.to_string(spell4_id)
          <> " of Creature2 "
          <> int.to_string(guess.creature_id)
          <> " is worth 0 at its difficulty "
          <> int.to_string(difficulty)
        }
    })
  })
}

/// The five creatures whose only auto-attack row is Spell4 7504, with the faction and the number
/// of their stored spawns (the world database's rows, measured on genesis_1762_measure on
/// 2026-12-04): 18917 Corporal Bridgewater and 20400 Exile Guard (faction 1109), 30280 Radiant
/// Sharpshot, 38638 Vigilant Sniper and 38640 Vigilant Gunner (faction 170).
const worthless_creatures = [
  #(18_917, 1109, 1, 12),
  #(20_400, 1109, 2, 12),
  #(30_280, 170, 3, 9),
  #(38_638, 170, 1, 12),
  #(38_640, 170, 2, 12),
]

/// The plan over the real tables for creatures with these rows, each at its stored spawns.
fn planned_real(
  tables tables: table_store.Tables,
  rows rows: List(creature_auto_attack.Row),
  spawns spawns: List(#(Int, Int)),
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
    spawns:,
    factions: creature_faction.none(),
  )
}

pub fn the_five_creatures_of_spell_7504_are_guessed_2764_from_their_rifles_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows =
    list.map(worthless_creatures, fn(creature) {
      creature_auto_attack.Row(
        creature_id: creature.0,
        spell4_id: 7504,
        order_index: 0,
      )
    })
  let spawns =
    list.flat_map(worthless_creatures, fn(creature) {
      list.repeat(#(creature.0, creature.1), creature.2)
    })
  assert list.length(spawns) == 9 as "9 stored spawns in all"
  let derived = planned_real(tables:, rows:, spawns:)
  assert derived.punching == [] && derived.no_strike == []
    as "none of the five punches or never strikes"
  assert derived.guesses
    == list.map(worthless_creatures, fn(creature) {
      Guess(
        creature_id: creature.0,
        spells: [2764],
        basis: HeldWeapon(Rifle),
        spawns: creature.2,
        apart: option.Some(creature_attack_guess.RowsWorthNothing),
      )
    })
    as "each is guessed Spell4 2764 from its held rifle, with its spawns"
  // The creature's difficulty, and the formula the guess strikes with at it: row 185030,
  // Technology 0.8 + Assault Power 0.8 (the 0.3 + 0.3 of 185022 is the low-difficulty row).
  list.each(worthless_creatures, fn(creature) {
    let difficulty = difficulty_of(tables:, creature_id: creature.0)
    assert difficulty == creature.3
      as {
        "Creature2 "
        <> int.to_string(creature.0)
        <> " is at difficulty "
        <> int.to_string(creature.3)
      }
    let assert Ok([#(effect, formula)]) =
      creature_attack.formulas(tables:, spell4_id: 2764, difficulty:)
      as "Spell4 2764 has one damage row at the difficulty"
    assert effect.id == 185_030 as "the row of difficulty 7 and above"
    let parameters =
      list.map(formula.parameters, fn(parameter) {
        #(damage.parameter_kind(parameter.kind), parameter.value)
      })
      |> list.filter(fn(parameter) { parameter.1 != 0.0 })
    assert list.map(parameters, fn(parameter) { parameter.0 })
      == [damage.Stat(damage.Technology), damage.Stat(damage.AssaultPower)]
      as "Technology and Assault Power"
    assert list.all(parameters, fn(parameter) {
      float.absolute_value(parameter.1 -. 0.8) <. 0.0001
    })
      as "each by 0.8"
  })
}

pub fn the_creatures_of_spells_22659_and_22660_keep_their_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // The 8 creatures whose rows are Spell4 22659 (38641, 50560) or 22660 (23344 to 23347, 23349,
  // 23350), which hit for Dexterity + Assault Power (measured on
  // genesis_1762_measure on 2026-12-04).
  let creatures = [
    #(23_344, 22_660, 786),
    #(23_345, 22_660, 786),
    #(23_346, 22_660, 786),
    #(23_347, 22_660, 786),
    #(23_349, 22_660, 786),
    #(23_350, 22_660, 786),
    #(38_641, 22_659, 171),
    #(50_560, 22_659, 171),
  ]
  let rows =
    list.map(creatures, fn(creature) {
      creature_auto_attack.Row(
        creature_id: creature.0,
        spell4_id: creature.1,
        order_index: 0,
      )
    })
  let derived =
    planned_real(
      tables:,
      rows:,
      spawns: list.map(creatures, fn(creature) { #(creature.0, creature.2) }),
    )
  assert derived.guesses == [] as "no guess: no row is set aside"
  assert list.map(derived.punching, fn(punch) { punch.reason })
    == list.repeat(HasRow, 8)
    as "all 8 creatures keep their row"
  assert creature_attack_guess.attack_rows(stored: rows, derived:, tables:)
    == rows
    as "and the kinds are given their rows as stored"
  // Beside them a creature with a row of Spell4 7504 has it set aside: the rule reads these
  // rows by what they give, not by their spell number.
  let beside = [
    creature_auto_attack.Row(
      creature_id: 18_917,
      spell4_id: 7504,
      order_index: 0,
    ),
    ..rows
  ]
  let derived =
    planned_real(tables:, rows: beside, spawns: [
      #(18_917, 1109),
      #(23_344, 786),
    ])
  let taken =
    creature_attack_guess.attack_rows(stored: beside, derived:, tables:)
  assert !list.any(taken, fn(row) { row.spell4_id == 7504 })
    as "a stored row worth 0 beside them does not reach the kinds"
  assert list.all(rows, list.contains(taken, _))
    as "and the eight rows of the others stay"
}

/// The plan over the real tables for every creature at one spawn of its own faction, with the
/// names the client's text file gives and the summoned creatures the tables name: no stored row,
/// weapon guesses left in, so the species and the turret guesses are the word's and the race's.
fn planned_named(
  tables tables: table_store.Tables,
) -> creature_attack_guess.Derived {
  planned_named_with(tables:, special_rows: [])
}

/// `planned_named` with these stored special rows, which a creature that has no attack row needs
/// to take part in combat (`combatant.fights`).
fn planned_named_with(
  tables tables: table_store.Tables,
  special_rows special_rows: List(creature_special.Row),
) -> creature_attack_guess.Derived {
  creature_attack_guess.plan(
    names: client_tables.creature_names(tables:),
    tables:,
    kill_named: set.new(),
    named: set.new(),
    summoned: creature_attack_guess.summoned_creatures(tables:),
    kind_rows: [],
    special_rows:,
    auto_attack_rows: [],
    retail_rows: [],
    spawns: list.map(creature2.all(tables), fn(creature) {
      #(creature.id, creature.faction_id)
    }),
    factions: creature_faction.none(),
  )
}

/// The attackable creatures whose name or description holds a species word, with the spells
/// the rule gives each (Jim's yes of 2026-12-04 for 51597 and 51598 and for Vind and the Squirg
/// critter). The 11 have 176 stored spawns on genesis_1762_measure (measured 2026-12-04).
const species_creatures = [
  #(51_597, [35_002], Spider),
  #(51_598, [35_002], Spider),
  #(71_884, [7267, 7270], Gronyx),
  #(71_885, [7267, 7270], Gronyx),
  #(59_369, [6909, 6910], Frizlet),
  #(24_066, [32_651], Squirg),
  #(30_666, [339], Vind),
  #(39_998, [339], Vind),
  #(43_264, [339], Vind),
  #(47_321, [339], Vind),
  #(49_282, [339], Vind),
]

/// The 12 creatures with a species word and no stored spawn (measured on genesis_1762_measure
/// on 2026-12-04): the rule reaches them too, so a spawn added later strikes with the family.
const species_creatures_without_a_spawn = [
  70_472, 71_358, 29_149, 70_523, 46_443, 24_822, 27_376, 34_203, 34_237, 44_414,
  44_766, 50_456,
]

pub fn the_11_attackable_species_word_creatures_are_guessed_their_family_spells_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let derived = planned_named(tables:)
  let by_word =
    list.filter(derived.guesses, fn(guess) {
      case guess.basis {
        SpeciesWord(_) -> True
        _ -> False
      }
    })
  list.each(species_creatures, fn(one) {
    let #(creature_id, spells, species) = one
    let found =
      list.find(by_word, fn(guess) { guess.creature_id == creature_id })
    assert found
      == Ok(Guess(
        creature_id:,
        spells:,
        basis: SpeciesWord(species),
        spawns: 1,
        apart: option.None,
      ))
      as {
        "Creature2 "
        <> int.to_string(creature_id)
        <> " is guessed its family's spells"
      }
  })
  let reached = list.map(by_word, fn(guess) { guess.creature_id })
  let names = client_tables.creature_names(tables:)
  list.each(species_creatures_without_a_spawn, fn(creature_id) {
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
      as "the creature has a Creature2 row"
    assert result.is_ok(creature_attack_guess.species_of(
      name: option.from_result(dict.get(names, creature_id)),
      description: creature.description,
    ))
      as {
        "Creature2 "
        <> int.to_string(creature_id)
        <> " holds a species word, so a spawn added later strikes with the family"
      }
  })
  // Here every Creature2 row stands once at its own faction with no stored row and no retail
  // record, so the word also reaches creatures the real run does not: those with a stored
  // attack row (75), no stored spawn or objective (459), that take no part in combat (21) or
  // that no player can attack (6), and the 15 a retail look share reaches first (the next
  // test). The count pins the rule: a new word or a wider match changes it.
  assert list.length(reached) == 315
    as "the word reaches this many Creature2 rows when each stands once at its own faction"
}

pub fn the_3_attackable_turrets_are_guessed_the_turret_spell_and_no_other_race_267_creature_is_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let derived = planned_named(tables:)
  let by_race =
    list.filter(derived.guesses, fn(guess) { guess.basis == TurretRace })
  let reached = list.map(by_race, fn(guess) { guess.creature_id })
  list.each([18_142, 26_068], fn(creature_id) {
    assert list.contains(reached, creature_id)
      as "the race reaches the turrets that stand at a faction a player can attack"
  })
  let assert Ok(third) = creature2.get(tables, Creature2Id(35_397))
    as "the third turret has a Creature2 row"
  assert third.unit_race_id == 267 as "the third attackable turret is race 267"
  // The third turret holds only a special row in the real run, and takes part in combat only
  // through it: with none here the plan leaves it out; with its special row it gets the spell.
  assert list.any(derived.punching, fn(punch) {
    punch.creature_id == 35_397
    && punch.reason == creature_attack_guess.TakesNoPartInCombat
  })
    as "with no stored row the third turret takes no part in combat"
  assert list.find_map(
      planned_named_with(tables:, special_rows: [
        creature_special.Row(
          creature_id: 35_397,
          spell4_id: 1,
          order_index: 0,
          cooldown_ms: 1000,
        ),
      ]).guesses,
      fn(guess) {
        case guess.creature_id == 35_397 {
          True -> Ok(guess.spells)
          False -> Error(Nil)
        }
      },
    )
    == Ok([23_121])
    as "the plan gives the third turret, which holds a special row, the turret spell (the coverage run counts it on the special-row line)"
  // Here every Creature2 row stands once at its own faction, so the race also reaches turrets
  // the real run does not (those with a stored attack row, no stored spawn or objective, no
  // part in combat or no player who can attack them). The count pins the rule.
  assert list.length(reached) == 81
    as "the race reaches this many race-267 Creature2 rows when each stands once at its own faction"
  list.each(by_race, fn(guess) {
    assert guess.spells == [23_121]
      as {
        "turret "
        <> int.to_string(guess.creature_id)
        <> " takes the turret spell"
      }
  })
  // The others of race 267 keep their reasons: 18680 and 26788 have a faction no player can
  // attack. 33597, 33658 and 33659 are only summoned on the real run (they have no stored
  // spawn); here each stands once, so they show the archetype the rule has no spell for.
  let punched = fn(creature_id) {
    list.find(derived.punching, fn(punch) { punch.creature_id == creature_id })
    |> result.map(fn(punch) { punch.reason })
  }
  list.each([18_680, 26_788], fn(creature_id) {
    assert punched(creature_id) == Ok(creature_attack_guess.NoPlayerCanAttack)
      as { "turret " <> int.to_string(creature_id) <> " no player can attack" }
  })
  list.each([33_597, 33_658, 33_659], fn(creature_id) {
    assert punched(creature_id)
      == Ok(creature_attack_guess.NoTurretSpell(archetype: 18))
      as {
        "turret "
        <> int.to_string(creature_id)
        <> " is of archetype 18, which has no turret spell"
      }
  })
  // Every race-267 creature the plan guesses is of archetype 13 or 14.
  let archetype_of = fn(creature_id) {
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
      as "the creature has a Creature2 row"
    creature.creature2_arche_type_id
  }
  list.each(by_race, fn(guess) {
    assert list.contains([13, 14], archetype_of(guess.creature_id))
      as "an attackable turret is archetype 13 or 14"
  })
}

pub fn every_species_and_turret_spell_loads_and_is_worth_something_at_its_creatures_difficulties_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Each spell at the difficulty of each creature that takes it: a spell worth 0 to every caster
  // there is a hand-back, not a choice. The pairs are printed for the record.
  let derived = planned_named(tables:)
  let pairs =
    list.flat_map(derived.guesses, fn(guess) {
      case guess.basis {
        SpeciesWord(_) | TurretRace -> {
          let difficulty =
            difficulty_of(tables:, creature_id: guess.creature_id)
          list.map(guess.spells, fn(spell4_id) { #(spell4_id, difficulty) })
        }
        _ -> []
      }
    })
    |> list.unique
    |> list.sort(by: fn(a, b) {
      order.break_tie(int.compare(a.0, b.0), int.compare(a.1, b.1))
    })
  io.println(
    "species and turret spell and difficulty: "
    <> string.join(
      list.map(pairs, fn(pair) {
        int.to_string(pair.0) <> "@" <> int.to_string(pair.1)
      }),
      " ",
    ),
  )
  list.each(pairs, fn(pair) {
    let #(spell4_id, difficulty) = pair
    assert creature_attack.loadable(tables:, spell4_id:, difficulty:) == Ok(Nil)
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " loads at difficulty "
        <> int.to_string(difficulty)
      }
    assert !creature_attack.worth_nothing(tables:, spell4_id:, difficulty:)
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is worth 0 at difficulty "
        <> int.to_string(difficulty)
        <> ": a hand-back"
      }
  })
  assert list.any(derived.guesses, fn(guess) {
    case guess.basis {
      SpeciesWord(_) | TurretRace -> True
      _ -> False
    }
  })
    as "the plan gives species and turret guesses to check"
}

pub fn a_species_word_creature_with_a_spawn_is_of_the_family_race_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Creature2.unitRaceId of the 11: Spider 149, Gronyx 121, Frizlet 183, Squirg 174, Vind 36.
  let race_of = fn(species) {
    case species {
      Spider -> 149
      Gronyx -> 121
      Frizlet -> 183
      Squirg -> 174
      Vind -> 36
    }
  }
  let names = client_tables.creature_names(tables:)
  list.each(species_creatures, fn(one) {
    let #(creature_id, _, species) = one
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
      as "the creature has a Creature2 row"
    assert creature_attack_guess.species_of(
        name: option.from_result(dict.get(names, creature_id)),
        description: creature.description,
      )
      == Ok(species)
      as {
        "Creature2 " <> int.to_string(creature_id) <> " holds its family's word"
      }
    assert creature.unit_race_id == race_of(species)
      as {
        "Creature2 " <> int.to_string(creature_id) <> " is of its family's race"
      }
  })
  assert list.length(species_creatures) == 11 as "11 creatures with a spawn"
}

/// The word creatures a retail look share reaches (15 on genesis_1762_measure, measured
/// 2026-12-04), with the set that look share gives each.
const look_share_word_creatures = [
  #(18_379, [6651, 6652]),
  #(24_237, [6651, 6652]),
  #(26_627, [7267, 7270]),
  #(27_375, [6909, 6910]),
  #(32_957, [7267, 7270]),
  #(36_269, [7267, 7270]),
  #(37_859, [7267, 7270]),
  #(45_938, [6909, 6910]),
  #(47_141, [7267, 7270]),
  #(54_977, [6651, 6652]),
  #(62_047, [7267, 7270]),
  #(62_062, [6651, 6652]),
  #(70_459, [7267, 7270]),
  #(70_482, [7267, 7270]),
  #(71_359, [7267, 7270]),
]

pub fn the_word_agrees_with_the_look_share_for_every_creature_both_reach_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert list.length(look_share_word_creatures) == 15
    as "the retail record's look shares reach 15 word creatures"
  let names = client_tables.creature_names(tables:)
  list.each(look_share_word_creatures, fn(one) {
    let #(creature_id, shared) = one
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
      as "the creature has a Creature2 row"
    let assert Ok(species) =
      creature_attack_guess.species_of(
        name: option.from_result(dict.get(names, creature_id)),
        description: creature.description,
      )
      as "the creature holds a species word"
    let archetype = creature.creature2_arche_type_id
    assert creature_attack_guess.species_spells(species:, archetype:) == shared
      as {
        "the word gives Creature2 "
        <> int.to_string(creature_id)
        <> " what its look share gives"
      }
  })
}
