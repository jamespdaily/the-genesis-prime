//// The attack a creature with no attack row of its own strikes with, as a marked guess.
//// The client holds no link from a creature to a spell (`creature.ai_data`), so a creature
//// with no `creature_kind` or `creature_auto_attack` row punched (the default row 0's Spell4
//// 5649). This module gives such a creature the shared attack of the weapon it holds, which
//// the client names in its Spell4 text, else the one spell set the retail creatures of its
//// look hold, and counts every creature it leaves punching by reason.
////
//// ```
//// retail rows, Creature2 ─▶ retail_look_sets ─▶ the retail sets of each look group
//// Creature2, its spawns' factions, the rows, the look group's sets ─▶ candidate_of ─▶ Candidate
//// Candidates, tables ─▶ judge ─▶ Derived(guesses, punching, no_strike)
//// stored rows, Derived ─▶ attack_rows ─▶ creature_auto_attack.Row ─▶ creature_kind.select
//// (the stored rows not set aside, then the guesses in memory)
//// ```
////
//// - **The weapon** is the ItemDisplay `objectModel` of `Creature2.itemIdDisplayItemRight`
////   when its Item2Type `itemSlotId` is 20; the folder after `Weapon` in the path is the
////   family (`Art\Item\Weapon\<Folder>\...`, copied into the visual at `0x140483d20`). The
////   ItemDisplay type id does not name the family: type 51 holds 2H Sword, Hammer, 1H Sword
////   and Mace.
//// - **The spells** are the client's shared attacks, named by weapon in Spell4's
////   `description` ("[AUTO-ATTACK](ct) Humanoid Shared 2H Staff - Auto-Attack - Tier 1"), a
////   pair in order, #1 then #2. The client links no weapon to a spell, so the join is a
////   server guess. The retail record names a spell the creature's retail set holds for 891
////   of the 996 creatures with a retail page and a weapon of the seven families, and puts #1
////   before #2 in every pair; hammer (56 of 87), scythe (4 of 16) and spear (0 of 4) agree too
////   seldom and keep punching.
//// - **The creature** is guessed when it has no `creature_kind` or `creature_auto_attack`
////   row, or only auto-attack rows that give every caster nothing (a creature with only
////   specials still is), takes part in combat
////   (`genesis_prime/data/world/combatant.fights`) and has a faction a player can attack: a
////   Friendly target is refused an attack (`0x1403ad540`), so a creature Friendly to both
////   player factions at every spawn has no player to strike. A spawn's faction is the one
////   `creature_faction` chooses, else its row's. A creature a kill, click, collect or talk
////   objective names (`objective_spawn.named_creatures`) is judged too when no stored spawn
////   stands it, by its own faction, which is the one the server sends for a placed row. A
////   creature only a SummonPet effect names keeps the punch (its real attack is a class
////   spell), and so does a Turret no stored row stands.
//// - **The look share** is for a creature the weapon gives no guess (it holds nothing, a
////   non-weapon, a hammer, a scythe or a spear, or a weapon with no shared attack). The client
////   names a creature's look by `Creature2.creature2DisplayGroupId`; the retail record's
////   creatures of one group hold one spell set in 93% of leave-one-out cases (1,520 of 1,633),
////   and one group-mate predicts the set in 73% of them against 12% for the punch. One retail
////   group-mate is a sample, and the guess counts its group-mates. A group whose creatures hold
////   two or more sets gives nothing. Only the stored `retail_record` rows that are not set
////   aside feed the join, never another guess, and the order is the held weapon, the look
////   share, then the punch.
//// - **A guess spell the creature cannot strike with** is one `creature_auto_attack.refusal_of`
////   refuses at its difficulty, or one that gives every caster nothing at the creature's own
////   difficulty (`creature_attack.worth_nothing`; a look-share set is kept at its retail mates'
////   difficulty); the creature keeps the punch and the count names the spell,
////   so no guess fails the start.
//// - **A destructible never strikes** (`CreationTypeEnum` 2), whatever it holds or looks like.
//// - **A prop, Jabbit or Splorg that no guess reaches never strikes**, in place of the punch.
////   The class is read from the Creature2 row (race 37 or 269 a prop, 259 a Jabbit, 260 a
////   Splorg, else archetype 29 a prop). The retail pages list no auto attack for props in 12
////   of 13 and for Jabbits and Splorgs in 11 of 11 matched creatures, so the punch would
////   invent an attack; a held weapon's guess or a look share still wins, since a guess is
////   one a retail page supports, and a guess the creature cannot strike with stays a
////   refusal to see. `Derived.no_strike` holds them; `no_strike_ids` gives them to
////   `creature_kind.select`, and `combatant.fights` is false for them, so a player may
////   still attack and kill them.
//// - **A stored auto attack worth 0 to every caster is set aside** (`partition_worth`): the
////   creature is judged by its guess as if it had no row, and no look share takes its set. The
////   report counts it apart (`Apart` `RowsWorthNothing`). One that a player cannot target, no kill
////   objective names and no guess reaches has no row at run time, so it never punches
////   (`SetAsideNoGuess`).
//// - **The species word and the turret race** are the last guess before the punch, for a
////   creature no weapon, look share or no-strike class reaches. The species is the whole word
////   Spider, Gronyx, Frizlet, Squirg or Vind (an optional "s", any case) in the creature's name
////   (`plan`'s `names`, which the shell reads from the client's text file for the ids `name_ids`
////   gives) or else its Creature2 `description`; Pell, Protector, Eldan, Augmentor
////   and Lopp are refused. A turret is race 267. The spells are the retail record's for the
////   family (`species_spells`, `turret_spells`); no retail page holds the family's attack for
////   Vind or the Squirg critter, so they are the weakest marks and the report counts them apart. A turret of an
////   archetype with no spell keeps the punch (`NoTurretSpell`).
//// - **Nothing is stored**: the guesses are in-memory auto-attack rows. The load and the
////   coverage run take the kinds from `attack_rows`: the stored rows that are not set aside,
////   then the guesses, before `creature_kind.select`.

import genesis_prime/data/ascii
import genesis_prime/data/gap
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{
  Creature2ArcheTypeId, Item2TypeId, ItemDisplayId, UnitRaceId,
}
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/item_display
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/world/combatant
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/unit/faction_level.{type Levels}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The Item2Type `itemSlotId` of a weapon.
const weapon_slot = 20

/// The `Creature2.creature2ArcheTypeId` of a prop; the race of a prop, a Jabbit or a Splorg
/// (`Creature2.unitRaceId` 37 or 269, 259, 260) is read first. That archetype 29 is a prop is a
/// marked guess: the client's Creature2ArcheType row holds only an icon and unit property
/// multipliers, no name, so the class rests on the retail pages' listing no auto attack for the
/// matched creatures (a sample), and the client's one archetype-29 creature the tests copy,
/// Creature2 74878, is an Exile Turret.
const prop_archetype = Creature2ArcheTypeId(29)

/// The weapon families whose shared attack a creature holding one strikes with.
pub type Family {
  OneHandSword
  TwoHandSword
  Pistols
  Rifle
  Claws
  Staff
  ShockPaddles
}

/// What a creature holds in its right hand, from its Creature2 row.
pub type Held {
  NothingHeld
  NoDisplayRow(display_id: Int)
  Held(item_slot_id: Int, model: String)
}

/// The look a creature shares: its `creature2DisplayGroupId` and the spell sets, in turn, of
/// the retail creatures of that group (one set for each creature with stored retail rows).
pub type Look {
  Look(group_id: Int, mates: List(List(Int)))
}

/// The classes of creature that never strike: a destructible by what it is, and the
/// classes whose retail pages list no auto attack (props in 12 of 13 matched creatures,
/// Jabbits and Splorgs in 11 of 11): a prop, a Jabbit and a Splorg.
pub type NoStrikeClass {
  Destructible
  Prop
  Jabbit
  Splorg
}

/// The families of creature whose name or description holds their word.
pub type Species {
  Spider
  Gronyx
  Frizlet
  Squirg
  Vind
}

/// What gives a creature with no weapon and no look share a family's attack: the species word
/// its name or description holds, or its race, a turret's; each with the creature's archetype.
pub type Kin {
  OfSpecies(species: Species, archetype: Int)
  OfTurret(archetype: Int)
}

/// What the rule needs to know of one creature.
pub type Candidate {
  Candidate(
    creature_id: Int,
    held: Held,
    fights: Bool,
    has_own_attack_row: Bool,
    spawn_factions: List(Int),
    own_faction: Int,
    summoned_only: Bool,
    look: Look,
    apart: Option(Apart),
    no_strike_class: Option(NoStrikeClass),
    kin: Option(Kin),
  )
}

/// A creature the coverage measure counts on a line of its own.
pub type Apart {
  SpecialsOnly
  KillNamedUntargetable
  /// A creature whose stored auto-attack rows all give every caster nothing.
  RowsWorthNothing
}

/// How a creature that still punches meets a player: the server's own classes for the counted
/// list, each a marked guess of the attack it gets.
pub type PunchClass {
  HostileOnSight
  StruckOnly
  Critter
}

/// The faction of the critters: a creature that stands only at it is a critter, not a fighter
/// (Map2: 8 creatures with a stored spawn, none Hostile).
const critter_faction = 174

/// The class of each creature, over the faction of each stored spawn (`nonplayer_spawns`) or,
/// for a creature with none, its own faction (a chosen faction replaces either). A creature at
/// a faction Hostile to a player faction fights on sight; else one at faction 174 is a critter;
/// else it is struck only.
pub fn punch_class_reader(
  tables tables: table_store.Tables,
  spawns spawns: List(#(Int, Int)),
  factions factions: Factions,
) -> fn(Int) -> PunchClass {
  let levels = faction_level.build(tables:)
  let spawned =
    list.fold(spawns, dict.new(), fn(found, spawn) {
      dict.upsert(found, spawn.0, fn(held) {
        [spawn.1, ..option.unwrap(held, [])]
      })
    })
  fn(creature_id) {
    let stored = case dict.get(spawned, creature_id) {
      Ok(found) -> found
      Error(Nil) ->
        creature2.get(tables:, id: id.Creature2Id(creature_id))
        |> result.map(fn(creature) { [creature.faction_id] })
        |> result.unwrap([])
    }
    let standing =
      list.map(stored, fn(own) {
        creature_faction.faction_for(factions:, creature2_id: creature_id, own:)
      })
    let fights = fn(faction) {
      let hostile =
        faction_level.hostile_to_players(levels:, faction_id: faction)
      hostile.exile || hostile.dominion
    }
    case list.any(standing, fights), list.contains(standing, critter_faction) {
      True, _ -> HostileOnSight
      False, True -> Critter
      False, False -> StruckOnly
    }
  }
}

/// The words of a class, for the coverage lines.
pub fn describe_class(class class: PunchClass) -> String {
  case class {
    HostileOnSight -> "hostile on sight"
    StruckOnly -> "struck only"
    Critter -> "critter of faction " <> int.to_string(critter_faction)
  }
}

/// The signal a guess comes from.
pub type Basis {
  HeldWeapon(Family)
  LookShare(group_id: Int, mates: Int)
  SpeciesWord(Species)
  TurretRace
}

/// A creature's guessed attacks, in turn.
pub type Guess {
  Guess(
    creature_id: Int,
    spells: List(Int),
    basis: Basis,
    spawns: Int,
    apart: Option(Apart),
  )
}

/// Why a creature keeps the punch.
pub type Reason {
  HasRow
  Summoned
  TakesNoPartInCombat
  NoPlayerCanAttack
  NoDisplayRowFor(display_id: Int)
  NotAWeapon
  HammerScytheSpear(folder: String)
  NoSharedAttack(folder: Option(String))
  NoRetailGroupMate
  GroupHoldsSeveralSets
  GuessRefused(spell4_id: Int, rule: String)
  NoStrike(class: NoStrikeClass)
  NoTurretSpell(archetype: Int)
  /// A creature set aside for a worthless row that no guess reaches, and that no kill objective
  /// names although a player cannot target it: it has no attack row at run time, so
  /// `combatant.fights` is false for it and it never punches. `reason` is why no guess reached it.
  SetAsideNoGuess(reason: Reason)
}

/// A creature that keeps the punch.
pub type Punch {
  Punch(creature_id: Int, reason: Reason, spawns: Int)
}

/// The rule's result.
pub type Derived {
  Derived(guesses: List(Guess), punching: List(Punch), no_strike: List(Punch))
}

/// The class of the creature of the Creature2 row, none for a creature outside the
/// no-strike classes.
pub fn no_strike_class_of(
  creature creature: Creature2,
) -> Option(NoStrikeClass) {
  use <- bool.guard(
    when: creature_unit_type.of_creation_type(
      creation_type: creature.creation_type_enum,
    )
      == creature_unit_type.Destructible,
    return: Some(Destructible),
  )
  case creature2.unit_race_id(creature) {
    UnitRaceId(37) | UnitRaceId(269) -> Some(Prop)
    UnitRaceId(259) -> Some(Jabbit)
    UnitRaceId(260) -> Some(Splorg)
    UnitRaceId(..) ->
      case creature2.creature2_arche_type_id(creature) == prop_archetype {
        True -> Some(Prop)
        False -> None
      }
  }
}

/// The Creature2 ids of the creatures that never strike, for `creature_kind.select`.
pub fn no_strike_ids(derived derived: Derived) -> Set(Int) {
  set.from_list(list.map(derived.no_strike, fn(punch) { punch.creature_id }))
}

/// The family of a weapon model folder.
pub fn family_of_folder(folder folder: String) -> Result(Family, Nil) {
  case folder {
    "Sword_1Hand" -> Ok(OneHandSword)
    "Sword_2Hand" -> Ok(TwoHandSword)
    "Pistols_1H" -> Ok(Pistols)
    "Rifle_2H" | "HeavyGun" -> Ok(Rifle)
    "Claws" -> Ok(Claws)
    "Staff" -> Ok(Staff)
    "Shock_Paddle" -> Ok(ShockPaddles)
    _ -> Error(Nil)
  }
}

/// The shared attacks of a family, in the order the creature strikes them (Spell4
/// `description`: "Humanoid Shared <family> - Auto-Attack #1", then "#2").
pub fn spells_of(family family: Family) -> List(Int) {
  case family {
    OneHandSword -> [5960]
    TwoHandSword -> [32_867, 32_868]
    Pistols -> [27_545, 27_546]
    Rifle -> [2764]
    Claws -> [2605, 2607]
    Staff -> [34_062]
    ShockPaddles -> [33_432, 33_433]
  }
}

/// The folder of a weapon model path, the segment after `Weapon` that a file or folder
/// follows, none when the path has none.
pub fn folder_of(model model: String) -> Option(String) {
  let segments =
    string.split(model, "\\") |> list.filter(fn(segment) { segment != "" })
  case
    list.drop_while(segments, fn(segment) {
      string.lowercase(segment) != "weapon"
    })
  {
    [_, folder, _, ..] -> Some(folder)
    _ -> None
  }
}

/// What the creature holds in its right hand: its ItemDisplay row's model and the slot of
/// the row's Item2Type, slot 0 when the table has none.
fn held_of(
  creature creature: Creature2,
  tables tables: table_store.Tables,
) -> Held {
  case creature.item_id_display_item_right {
    0 -> NothingHeld
    display_id ->
      case item_display.get(tables:, id: ItemDisplayId(display_id)) {
        Error(Nil) -> NoDisplayRow(display_id:)
        Ok(display) ->
          Held(
            item_slot_id: item2_type.get(
              tables:,
              id: Item2TypeId(display.item2_type_id),
            )
              |> result.map(fn(kind) { kind.item_slot_id })
              |> result.unwrap(0),
            model: display.object_model,
          )
      }
  }
}

/// The spell sets of the retail creatures of each look group, by group id: each creature with
/// stored retail rows and its spells in the order of `order_index`, by creature id. A creature
/// with no Creature2 row or in look group 0 (which names no look) is in no group.
pub fn retail_look_sets(
  tables tables: table_store.Tables,
  retail_rows retail_rows: List(creature_auto_attack.Row),
) -> Dict(Int, List(#(Int, List(Int)))) {
  list.group(retail_rows, fn(row) { row.creature_id })
  |> dict.to_list
  |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
  |> list.fold(dict.new(), fn(found, creature) {
    let #(creature_id, rows) = creature
    case creature2.get(tables:, id: id.Creature2Id(creature_id)) {
      Ok(row) if row.creature2_display_group_id != 0 -> {
        let spells =
          list.sort(rows, fn(one, other) {
            int.compare(one.order_index, other.order_index)
          })
          |> list.map(fn(row) { row.spell4_id })
        dict.upsert(found, row.creature2_display_group_id, fn(held) {
          list.append(option.unwrap(held, []), [#(creature_id, spells)])
        })
      }
      _ -> found
    }
  })
}

/// The candidate of one Creature2 row. `with_attack_row` holds the creatures with a kind row or
/// an auto-attack row that is not set aside, `with_any_row` those, the ones with a special row
/// and the set-aside ones (the rows `combatant.fights` reads); `spawn_factions` the faction of each stored spawn by creature;
/// `retail_by_group` the retail creatures of each look group (`retail_look_sets`).
pub fn candidate_of(
  creature creature: Creature2,
  name name: Option(String),
  tables tables: table_store.Tables,
  kill_named kill_named: Set(Int),
  named named: Set(Int),
  summoned summoned: Set(Int),
  with_attack_row with_attack_row: Set(Int),
  with_any_row with_any_row: Set(Int),
  spawn_factions spawn_factions: Dict(Int, List(Int)),
  retail_by_group retail_by_group: Dict(Int, List(#(Int, List(Int)))),
  factions factions: Factions,
) -> Candidate {
  let own_factions = dict.get(spawn_factions, creature.id) |> result.unwrap([])
  let has_special_only =
    set.contains(with_any_row, creature.id)
    && !set.contains(with_attack_row, creature.id)
  let kill_named_untargetable =
    set.contains(kill_named, creature.id) && combatant.untargetable(creature:)
  Candidate(
    creature_id: creature.id,
    held: held_of(creature:, tables:),
    fights: combatant.fights(
      kill_named:,
      has_attack_row: set.contains(with_any_row, creature.id),
      no_strike: False,
      gives_or_receives_quest: creature_quest.gives_or_receives_quest(creature),
      creature:,
    ),
    has_own_attack_row: set.contains(with_attack_row, creature.id),
    spawn_factions: list.map(own_factions, fn(own) {
      creature_faction.faction_for(factions:, creature2_id: creature.id, own:)
    }),
    own_faction: creature_faction.faction_for(
      factions:,
      creature2_id: creature.id,
      own: creature.faction_id,
    ),
    summoned_only: set.contains(summoned, creature.id)
      && !set.contains(named, creature.id)
      && own_factions == [],
    look: Look(
      group_id: creature.creature2_display_group_id,
      mates: dict.get(retail_by_group, creature.creature2_display_group_id)
        |> result.unwrap([])
        |> list.filter(fn(mate) { mate.0 != creature.id })
        |> list.map(fn(mate) { mate.1 }),
    ),
    apart: case has_special_only, kill_named_untargetable {
      True, _ -> Some(SpecialsOnly)
      False, True -> Some(KillNamedUntargetable)
      False, False -> None
    },
    no_strike_class: no_strike_class_of(creature:),
    kin: kin_of(creature:, name:),
  )
}

/// The Creature2 unitRaceId of a turret (`Creature2.unitRaceId`).
const turret_race = 267

/// The archetypes of a turret that attacks with the turret spell: the ones the retail turrets
/// of race 267 hold it under (14 of 14 overlap it).
const turret_archetypes = [13, 14]

/// The Spell4 of the turret attack, "[AUTO-ATTACK](ct) Turret" (the plain turret text; 44283 is
/// the Guard Turret variant, which no creature of this rule reaches).
const turret_spell = 23_121

/// The archetype of a spider that fights from range (retail race 149 archetype 11: 15 of 15 hold
/// Spell4 35002, none the melee spider's 6651).
const ranged_spider_archetype = 11

/// The kin of the creature, none for one that holds no species word and is no turret. A turret
/// is told by its race; any other by the word its name (`name`, the client's text) or its
/// description holds.
fn kin_of(
  creature creature: Creature2,
  name name: Option(String),
) -> Option(Kin) {
  let archetype = creature.creature2_arche_type_id
  case creature2.unit_race_id(creature) {
    UnitRaceId(value) if value == turret_race -> Some(OfTurret(archetype:))
    UnitRaceId(..) ->
      species_of(name:, description: creature.description)
      |> result.map(fn(species) { OfSpecies(species:, archetype:) })
      |> option.from_result
  }
}

/// The species whose word the name or the description holds as a whole word, with an optional
/// plural, in any case: the first such word of the name, else of the description. The words
/// Pell, Protector, Eldan, Augmentor and Lopp name none (the retail record does not support
/// them).
pub fn species_of(
  name name: Option(String),
  description description: String,
) -> Result(Species, Nil) {
  result.lazy_or(
    option.to_result(name, Nil)
      |> result.try(fn(name) { species_in(text: name) }),
    fn() { species_in(text: description) },
  )
}

fn species_in(text text: String) -> Result(Species, Nil) {
  string.to_graphemes(text)
  |> list.chunk(by: ascii.is_letter)
  |> list.filter_map(fn(chunk) {
    case chunk {
      [first, ..] ->
        case ascii.is_letter(first) {
          True -> Ok(string.lowercase(string.concat(chunk)))
          False -> Error(Nil)
        }
      [] -> Error(Nil)
    }
  })
  |> list.find_map(fn(word) {
    case word {
      "spider" | "spiders" -> Ok(Spider)
      "gronyx" | "gronyxs" -> Ok(Gronyx)
      "frizlet" | "frizlets" -> Ok(Frizlet)
      "squirg" | "squirgs" -> Ok(Squirg)
      "vind" | "vinds" -> Ok(Vind)
      _ -> Error(Nil)
    }
  })
}

/// The spells of a species for a creature of this archetype, in turn: the client names each in
/// its Spell4 text ("[AUTO-ATTACK](ct) Spider"), and a marked guess says the family's
/// creatures strike with them (the retail record: Spider 29 of 37, Gronyx 22 of 22, Frizlet 4
/// of 4; no retail page holds the attack of Vind or of the Squirg critter).
pub fn species_spells(
  species species: Species,
  archetype archetype: Int,
) -> List(Int) {
  case species {
    Spider if archetype == ranged_spider_archetype -> [35_002]
    Spider -> [6651, 6652]
    Gronyx -> [7267, 7270]
    Frizlet -> [6909, 6910]
    Squirg -> [32_651]
    Vind -> [339]
  }
}

/// The spells of a turret of this archetype, none for an archetype the retail turrets do not
/// support the turret spell for.
pub fn turret_spells(archetype archetype: Int) -> List(Int) {
  case list.contains(turret_archetypes, archetype) {
    True -> [turret_spell]
    False -> []
  }
}

/// The weapon folders whose shared attack the retail record does not support.
const unsupported_folders = ["Hammer_2H", "Scythe", "Spear_2H"]

/// The family of what the candidate holds, or the reason it gives none; a candidate that
/// holds nothing gives no reason, since its look tells it.
fn family_held(held held: Held) -> Result(Family, Option(Reason)) {
  case held {
    NothingHeld -> Error(None)
    NoDisplayRow(display_id:) -> Error(Some(NoDisplayRowFor(display_id:)))
    Held(item_slot_id:, ..) if item_slot_id != weapon_slot ->
      Error(Some(NotAWeapon))
    Held(model:, ..) ->
      case folder_of(model:) {
        None -> Error(Some(NoSharedAttack(folder: None)))
        Some(folder) ->
          case family_of_folder(folder:) {
            Ok(family) -> Ok(family)
            Error(Nil) ->
              case list.contains(unsupported_folders, folder) {
                True -> Error(Some(HammerScytheSpear(folder:)))
                False -> Error(Some(NoSharedAttack(folder: Some(folder))))
              }
          }
      }
  }
}

/// The in-memory auto-attack rows of a creature's spells, in turn.
pub fn rows_of(
  creature_id creature_id: Int,
  spells spells: List(Int),
) -> List(creature_auto_attack.Row) {
  list.index_map(spells, fn(spell4_id, order_index) {
    creature_auto_attack.Row(creature_id:, spell4_id:, order_index:)
  })
}

/// The first spell the creature cannot strike with, with its sentence: one the load's check of
/// an auto-attack row refuses, or one that gives every caster nothing at the creature's own
/// difficulty (`creature_attack.worth_nothing`). A look-share set is kept at the retail
/// mate's difficulty, so it can be worth 0 at the taker's.
fn first_refused(
  creature_id creature_id: Int,
  spells spells: List(Int),
  tables tables: table_store.Tables,
) -> Result(#(Int, String), Nil) {
  list.find_map(rows_of(creature_id:, spells:), fn(row) {
    case
      creature_auto_attack.refusal_of(
        row:,
        tables:,
        kind_creature_ids: set.new(),
      )
    {
      Ok(rule) -> Ok(#(row.spell4_id, rule))
      Error(Nil) -> worth_nothing_to(row:, tables:)
    }
  })
}

/// The sentence of a row whose spell gives every caster nothing at its creature's difficulty.
fn worth_nothing_to(
  row row: creature_auto_attack.Row,
  tables tables: table_store.Tables,
) -> Result(#(Int, String), Nil) {
  use creature <- result.try(creature2.get(
    tables:,
    id: id.Creature2Id(row.creature_id),
  ))
  let difficulty = creature.creature2_difficulty_id
  case
    creature_attack.worth_nothing(
      tables:,
      spell4_id: row.spell4_id,
      difficulty:,
    )
  {
    False -> Error(Nil)
    True ->
      Ok(#(
        row.spell4_id,
        "the guess Spell4 "
          <> int.to_string(row.spell4_id)
          <> " of Creature2 "
          <> int.to_string(row.creature_id)
          <> " gives 0 to every caster at its difficulty "
          <> int.to_string(difficulty),
      ))
  }
}

/// The guess of one candidate, or the reason it keeps the punch.
fn judge_one(
  candidate candidate: Candidate,
  tables tables: table_store.Tables,
  levels levels: Levels,
) -> Result(Guess, Punch) {
  let spawns = list.length(candidate.spawn_factions)
  let punch = fn(reason) {
    Punch(creature_id: candidate.creature_id, reason:, spawns:)
  }
  // A creature with no stored spawn stands with its own faction, as a placed or summoned
  // row does (`spawn.creature_row`).
  let factions = case candidate.spawn_factions {
    [] -> [candidate.own_faction]
    stored -> stored
  }
  // Before every guess: what a destructible holds or looks like gives it no attack.
  use <- bool.guard(
    candidate.no_strike_class == Some(Destructible),
    Error(punch(NoStrike(class: Destructible))),
  )
  use <- bool.guard(candidate.has_own_attack_row, Error(punch(HasRow)))
  use <- bool.guard(!candidate.fights, Error(punch(TakesNoPartInCombat)))
  use <- bool.guard(candidate.summoned_only, Error(punch(Summoned)))
  use <- bool.guard(
    !list.any(factions, fn(faction) {
      faction_level.attackable_by_either(levels:, unit: faction)
    }),
    Error(punch(NoPlayerCanAttack)),
  )
  let guess = fn(spells, basis) {
    case first_refused(creature_id: candidate.creature_id, spells:, tables:) {
      Ok(#(spell4_id, rule)) -> Error(punch(GuessRefused(spell4_id:, rule:)))
      Error(Nil) ->
        Ok(Guess(
          creature_id: candidate.creature_id,
          spells:,
          basis:,
          spawns:,
          apart: candidate.apart,
        ))
    }
  }
  case family_held(held: candidate.held) {
    Ok(family) -> guess(spells_of(family:), HeldWeapon(family))
    Error(weapon_reason) ->
      case list.unique(candidate.look.mates) {
        [spells] ->
          guess(
            spells,
            LookShare(
              group_id: candidate.look.group_id,
              mates: list.length(candidate.look.mates),
            ),
          )
        mates -> {
          // A creature that holds something keeps what the weapon says; one that holds
          // nothing is told by its look.
          let no_share = case mates {
            [] -> NoRetailGroupMate
            _ -> GroupHoldsSeveralSets
          }
          // A creature of the no-strike class that no guess reached never strikes: the
          // retail pages list it no attack, so the punch would invent one.
          case candidate.no_strike_class, candidate.kin {
            Some(class), _ -> Error(punch(NoStrike(class:)))
            None, Some(OfSpecies(species:, archetype:)) ->
              guess(species_spells(species:, archetype:), SpeciesWord(species))
            None, Some(OfTurret(archetype:)) ->
              case turret_spells(archetype:) {
                [] -> Error(punch(NoTurretSpell(archetype:)))
                spells -> guess(spells, TurretRace)
              }
            None, None -> Error(punch(option.unwrap(weapon_reason, no_share)))
          }
        }
      }
  }
}

/// The guesses and the creatures that keep the punch, in the order of the candidates.
pub fn judge(
  candidates candidates: List(Candidate),
  tables tables: table_store.Tables,
) -> Derived {
  let levels = faction_level.build(tables:)
  let judged =
    list.map(candidates, fn(candidate) {
      judge_one(candidate:, tables:, levels:)
    })
  let #(no_strike, punching) =
    list.filter_map(judged, fn(one) {
      case one {
        Ok(..) -> Error(Nil)
        Error(punch) -> Ok(punch)
      }
    })
    |> list.partition(fn(punch) {
      case punch.reason {
        NoStrike(..) -> True
        HasRow
        | Summoned
        | TakesNoPartInCombat
        | NoPlayerCanAttack
        | NoDisplayRowFor(..)
        | NotAWeapon
        | HammerScytheSpear(..)
        | NoSharedAttack(..)
        | NoRetailGroupMate
        | GroupHoldsSeveralSets
        | GuessRefused(..)
        | NoTurretSpell(..)
        | SetAsideNoGuess(..) -> False
      }
    })
  Derived(
    guesses: list.filter_map(judged, fn(one) { one }),
    punching:,
    no_strike:,
  )
}

/// The Creature2 ids a SummonPet effect (Spell4Effects `effectType` 98) of the tables names in
/// `dataBits00`, which have a Creature2 row.
pub fn summoned_creatures(tables tables: table_store.Tables) -> Set(Int) {
  spell4_effects.all(tables)
  |> list.filter(fn(effect) {
    effect_kind.kind_of(effect_type: effect.effect_type)
    == effect_kind.SummonPet
  })
  |> list.map(fn(effect) { effect.data_bits00 })
  |> list.filter(fn(creature_id) {
    result.is_ok(creature2.get(tables:, id: id.Creature2Id(creature_id)))
  })
  |> set.from_list
}

/// The derived guesses as in-memory auto-attack rows for `creature_kind.select`.
pub fn guess_rows(derived derived: Derived) -> List(creature_auto_attack.Row) {
  list.flat_map(derived.guesses, fn(guess) {
    rows_of(creature_id: guess.creature_id, spells: guess.spells)
  })
}

/// The stored auto-attack rows split into the ones the kinds keep and the ones set aside, in
/// their order: a row whose spell gives every caster nothing at its creature's difficulty
/// (`creature_attack.worth_nothing`) is set aside, so the creature is judged by its guess. A row
/// of a creature with no Creature2 row is kept: the kind load refuses it, as it did.
fn partition_worth(
  rows rows: List(creature_auto_attack.Row),
  tables tables: table_store.Tables,
) -> #(List(creature_auto_attack.Row), List(creature_auto_attack.Row)) {
  list.partition(rows, fn(row) {
    creature2.get(tables:, id: id.Creature2Id(row.creature_id))
    |> result.map(fn(creature) {
      !creature_attack.worth_nothing(
        tables:,
        spell4_id: row.spell4_id,
        difficulty: creature.creature2_difficulty_id,
      )
    })
    |> result.unwrap(or: True)
  })
}

/// The auto-attack rows the creature kinds are taken from, the one set the load and the
/// coverage run both read: the stored rows that are not set aside (`partition_worth`), then
/// the guesses.
pub fn attack_rows(
  stored stored: List(creature_auto_attack.Row),
  derived derived: Derived,
  tables tables: table_store.Tables,
) -> List(creature_auto_attack.Row) {
  let #(kept, _) = partition_worth(rows: stored, tables:)
  list.append(kept, guess_rows(derived:))
}

/// The whole derivation for a load: every creature with a spawn, every creature `named` and
/// every one `summoned` (with a Creature2 row), judged. `spawns` holds the
/// Creature2 id and the faction of each stored spawn the server starts as a NonPlayer.
pub fn plan(
  tables tables: table_store.Tables,
  kill_named kill_named: Set(Int),
  named named: Set(Int),
  summoned summoned: Set(Int),
  kind_rows kind_rows: List(creature_kind.Row),
  special_rows special_rows: List(creature_special.Row),
  auto_attack_rows auto_attack_rows: List(creature_auto_attack.Row),
  retail_rows retail_rows: List(creature_auto_attack.Row),
  spawns spawns: List(#(Int, Int)),
  factions factions: Factions,
  names names: Dict(Int, String),
) -> Derived {
  // A stored row worth nothing to every caster is set aside: it is no retail evidence of an
  // attack, and the creature is judged by its guess unless a kind row or a kept row gives it
  // an attack. The creature still counts as armed for `combatant.fights`.
  let #(kept_rows, aside_rows) =
    partition_worth(rows: auto_attack_rows, tables:)
  let #(kept_retail, _) = partition_worth(rows: retail_rows, tables:)
  let retail_by_group = retail_look_sets(tables:, retail_rows: kept_retail)
  let with_attack_row =
    set.union(
      set.from_list(list.map(kind_rows, fn(row) { row.creature_id })),
      set.from_list(list.map(kept_rows, fn(row) { row.creature_id })),
    )
  let set_aside =
    set.from_list(list.map(aside_rows, fn(row) { row.creature_id }))
    |> set.difference(with_attack_row)
  let with_any_row =
    set.union(
      with_attack_row,
      set.from_list(list.map(special_rows, fn(row) { row.creature_id })),
    )
    |> set.union(set_aside)
  let spawn_factions =
    list.fold(list.reverse(spawns), dict.new(), fn(found, spawn) {
      dict.upsert(found, spawn.0, fn(held) {
        [spawn.1, ..option.unwrap(held, [])]
      })
    })
  let candidates =
    reached(
      spawned: set.from_list(dict.keys(spawn_factions)),
      named:,
      summoned:,
    )
    |> list.sort(int.compare)
    |> list.filter_map(fn(creature_id) {
      creature2.get(tables:, id: id.Creature2Id(creature_id))
    })
    |> list.filter(fn(creature) {
      // A Turret that no stored NonPlayer row stands starts as a fighting Turret only for a
      // creature with a kind row (`nonplayer_spawns`), so a guess would change what it is.
      dict.has_key(spawn_factions, creature.id)
      || creature_unit_type.of_creation_type(
        creation_type: creature.creation_type_enum,
      )
      != creature_unit_type.Turret
    })
    |> list.map(fn(creature) {
      let candidate =
        candidate_of(
          creature:,
          name: option.from_result(dict.get(names, creature.id)),
          tables:,
          kill_named:,
          named:,
          summoned:,
          with_attack_row:,
          with_any_row:,
          spawn_factions:,
          retail_by_group:,
          factions:,
        )
      case set.contains(set_aside, creature.id) {
        True -> Candidate(..candidate, apart: Some(RowsWorthNothing))
        False -> candidate
      }
    })
  let derived = judge(candidates:, tables:)
  // A set-aside creature a player cannot target, that no kill objective names and that no guess
  // reached, has no row at run time (`combatant.fights` reads `creature_kind.has_row`): it never
  // punches, so it is not counted as still punching.
  let never_armed =
    set.filter(set_aside, fn(creature_id) {
      !set.contains(kill_named, creature_id)
      && creature2.get(tables:, id: id.Creature2Id(creature_id))
      |> result.map(fn(creature) { combatant.untargetable(creature:) })
      |> result.unwrap(or: False)
    })
  Derived(
    ..derived,
    punching: list.map(derived.punching, fn(punch) {
      case set.contains(never_armed, punch.creature_id) {
        True -> Punch(..punch, reason: SetAsideNoGuess(reason: punch.reason))
        False -> punch
      }
    }),
  )
}

/// The creatures the plan can judge and the text id of each one's name: every creature with a
/// stored NonPlayer spawn row, every one `named` and every one a SummonPet effect summons, that
/// has a Creature2 row. The shell reads exactly these texts from the client's text file and
/// hands them to `plan_of_rows` as `names`.
pub fn name_ids(
  tables tables: table_store.Tables,
  named named: Set(Int),
  spawn_rows spawn_rows: List(Row),
) -> Dict(Int, Int) {
  reached(
    spawned: set.from_list(
      list.map(nonplayer_spawns(rows: spawn_rows), fn(spawn) { spawn.0 }),
    ),
    named:,
    summoned: summoned_creatures(tables:),
  )
  |> list.filter_map(fn(creature_id) {
    creature2.get(tables:, id: id.Creature2Id(creature_id))
    |> result.map(fn(creature) {
      #(creature.id, creature.localized_text_id_name)
    })
  })
  |> dict.from_list
}

/// The Creature2 ids the plan can judge, before the Creature2 table drops the ones with no row:
/// the creatures with a stored spawn, those `named` and those `summoned`.
fn reached(
  spawned spawned: Set(Int),
  named named: Set(Int),
  summoned summoned: Set(Int),
) -> List(Int) {
  set.union(spawned, named) |> set.union(summoned) |> set.to_list
}

/// The Creature2 id and faction of each stored spawn row the server starts as a NonPlayer, the
/// spawns the plan counts. A Turret row is not one: it starts as a fighting Turret only for a
/// creature with a kind row, so a guess would change what it is.
pub fn nonplayer_spawns(rows rows: List(Row)) -> List(#(Int, Int)) {
  list.filter_map(rows, fn(row) {
    case creature_unit_type.of_entity_type(entity_type: row.entity_type) {
      Ok(creature_unit_type.NonPlayer) -> Ok(#(row.creature_id, row.faction_id))
      _ -> Error(Nil)
    }
  })
}

/// The coverage lines for the creatures that fight on sight (`combatant.class_report`) over the
/// tables, the stored spawn rows and the chosen factions: the spawns counted are the stored
/// NonPlayer rows of each creature.
pub fn fights_on_sight_report(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  rows rows: List(Row),
  factions factions: Factions,
) -> List(String) {
  combatant.class_report(
    class: combatant.class_of(tables:, kills:, has_override: fn(creature2_id) {
      result.is_ok(creature_faction.chosen_of(factions:, creature2_id:))
    }),
    spawned: nonplayer_spawns(rows:)
      |> list.map(fn(spawn) { spawn.0 })
      |> set.from_list,
  )
}

/// The coverage line for the creatures whose uiFlags has bit 0x4000 (a player cannot target
/// them): how many Creature2 rows carry it and how many of those the rule `combatant.fights`
/// arms (`has_attack_row` says whether a creature holds an attack row of its own), then how many
/// creatures have a stored spawn row and how many of those have a NonPlayer or Turret one.
pub fn untargetable_ui_report(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  has_attack_row has_attack_row: fn(Int) -> Bool,
  rows rows: List(Row),
) -> String {
  let kill_named = combatant.kill_named(tables:, kills:)
  let flagged = list.filter(creature2.all(tables), combatant.refused_as_target)
  let armed =
    list.count(flagged, fn(creature) {
      combatant.fights(
        kill_named:,
        has_attack_row: has_attack_row(creature.id),
        no_strike: False,
        gives_or_receives_quest: creature_quest.gives_or_receives_quest(
          creature,
        ),
        creature:,
      )
    })
  let ids = set.from_list(list.map(flagged, fn(creature) { creature.id }))
  let spawned =
    list.filter(rows, fn(row) { set.contains(ids, row.creature_id) })
  let fighters =
    list.filter(spawned, fn(row) {
      creature_unit_type.is_fighting(entity_type: row.entity_type)
    })
  let creatures_of = fn(rows: List(Row)) {
    list.map(rows, fn(row) { row.creature_id })
    |> set.from_list
    |> set.size
    |> int.to_string
  }
  "Creatures whose Creature2 uiFlags has bit 0x4000 (the client refuses a player's target; read by combatant.fights) armed to fight: "
  <> int.to_string(armed)
  <> " of "
  <> int.to_string(list.length(flagged))
  <> " Creature2 rows ("
  <> creatures_of(spawned)
  <> " with world spawns, "
  <> creatures_of(fighters)
  <> " of those with a fighter spawn)"
}

/// The coverage line for the creatures a player cannot target (Creature2 flags bit 0, no uiFlags
/// bit 8) that have a stored attack row of their own (a creature_kind row above row 0, a
/// creature_auto_attack row or a creature_special row) and a stored NonPlayer spawn at a faction
/// Hostile to a player: how many creatures, how many spawn rows, and how many a kill objective
/// names, with their Creature2 ids.
pub fn strikers_report(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  kind_rows kind_rows: List(creature_kind.Row),
  special_rows special_rows: List(creature_special.Row),
  auto_attack_rows auto_attack_rows: List(creature_auto_attack.Row),
  rows rows: List(Row),
  factions factions: Factions,
) -> List(String) {
  // The default creature_kind row 0 names no Creature2 row, so it arms no creature.
  let armed =
    set.from_list(
      list.flatten([
        list.map(kind_rows, fn(row) { row.creature_id }),
        list.map(special_rows, fn(row) { row.creature_id }),
        list.map(auto_attack_rows, fn(row) { row.creature_id }),
      ]),
    )
  let levels = faction_level.build(tables:)
  let hostile_spawns =
    list.filter(nonplayer_spawns(rows:), fn(spawn) {
      let #(creature_id, own) = spawn
      let hostile =
        faction_level.hostile_to_players(
          levels:,
          faction_id: creature_faction.faction_for(
            factions:,
            creature2_id: creature_id,
            own:,
          ),
        )
      hostile.exile || hostile.dominion
    })
  let spawned = set.from_list(list.map(hostile_spawns, fn(spawn) { spawn.0 }))
  let kill_named = combatant.kill_named(tables:, kills:)
  let ids =
    creature2.all(tables)
    |> list.filter(fn(creature) {
      combatant.untargetable(creature:)
      && !combatant.drawn_dead(creature:)
      && set.contains(armed, creature.id)
      && set.contains(spawned, creature.id)
    })
    |> list.map(fn(creature) { creature.id })
    |> list.sort(int.compare)
  let named = list.filter(ids, set.contains(kill_named, _))
  let id_list = fn(ids: List(Int)) {
    "Creature2 ids " <> string.join(list.map(ids, int.to_string), ", ")
  }
  let ours = set.from_list(ids)
  [
    "Creatures a player cannot target that the retail record gives an attack row and that spawn at a faction Hostile to a player: creatures "
    <> int.to_string(list.length(ids))
    <> ", spawns "
    <> int.to_string(
      list.count(hostile_spawns, fn(spawn) { set.contains(ours, spawn.0) }),
    )
    <> ", kill-named "
    <> int.to_string(list.length(named))
    <> " ("
    <> id_list(named)
    <> "), "
    <> id_list(ids),
  ]
}

/// The plan of a content load, over the stored spawn rows and the table rows it reads: what
/// the load and the coverage measure both derive.
pub fn plan_of_rows(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  kind_rows kind_rows: List(creature_kind.Row),
  special_rows special_rows: List(creature_special.Row),
  auto_attack_rows auto_attack_rows: List(creature_auto_attack.Row),
  retail_rows retail_rows: List(creature_auto_attack.Row),
  spawn_rows spawn_rows: List(Row),
  named named: Set(Int),
  factions factions: Factions,
  names names: Dict(Int, String),
) -> Derived {
  plan(
    tables:,
    kill_named: combatant.kill_named(tables:, kills:),
    named:,
    summoned: summoned_creatures(tables:),
    kind_rows:,
    special_rows:,
    auto_attack_rows:,
    retail_rows:,
    spawns: nonplayer_spawns(rows: spawn_rows),
    factions:,
    names:,
  )
}

/// The sentence of a reason, for the coverage lines.
pub fn describe_reason(reason reason: Reason) -> String {
  case reason {
    HasRow -> "has an attack row of its own"
    Summoned ->
      "is summoned by a SummonPet effect, whose real attack is a class spell"
    TakesNoPartInCombat -> "takes no part in combat"
    NoPlayerCanAttack -> "no player faction can attack it"
    NoDisplayRowFor(display_id:) ->
      "its weapon's display row "
      <> int.to_string(display_id)
      <> " is not in the client's ItemDisplay"
    NotAWeapon -> "holds an item that is not a weapon"
    HammerScytheSpear(folder:) ->
      "holds a "
      <> folder
      <> ", whose shared attack the retail record does not support"
    NoSharedAttack(folder: Some(folder)) ->
      "holds a " <> folder <> ", which has no shared attack"
    NoSharedAttack(folder: None) -> "holds a weapon with no model folder"
    NoRetailGroupMate ->
      "its look group holds no retail creature with attack rows"
    GroupHoldsSeveralSets ->
      "the retail creatures of its look group hold two or more spell sets"
    GuessRefused(spell4_id:, rule:) ->
      "its guessed Spell4 "
      <> int.to_string(spell4_id)
      <> " is refused: "
      <> rule
    NoTurretSpell(archetype:) ->
      "a turret of archetype "
      <> int.to_string(archetype)
      <> ", which has no turret spell"
    NoStrike(class: Destructible) -> "a destructible, which strikes nobody"
    NoStrike(class: Prop) -> "a prop, which the retail pages list no attack for"
    NoStrike(class: Jabbit) ->
      "a Jabbit, which the retail pages list no attack for"
    NoStrike(class: Splorg) ->
      "a Splorg, which the retail pages list no attack for"
    SetAsideNoGuess(reason:) ->
      "its stored auto attack is worth nothing to every caster and it is untargetable, so it has no attack row: "
      <> describe_reason(reason:)
  }
}

/// "creatures C, spawns S", the end of each report line.
pub fn counts(creatures creatures: Int, spawns spawns: Int) -> String {
  "creatures "
  <> int.to_string(creatures)
  <> ", spawns "
  <> int.to_string(spawns)
}

/// The coverage line for the creatures whose name text id the client's text file lacks: the
/// species word is read from their description alone.
pub fn lacking_name_line(
  lacking lacking: List(#(Int, Int)),
  spawns spawns: List(#(Int, Int)),
) -> String {
  let lacking_ids =
    set.from_list(list.map(lacking, fn(creature) { creature.0 }))
  "attack guess, name text the client's file lacks, so the species word is read from the description alone: "
  <> counts(
    creatures: list.length(lacking),
    spawns: list.count(spawns, fn(spawn) { set.contains(lacking_ids, spawn.0) }),
  )
}

/// The look-share guesses by the number of retail group-mates they rest on: the label and
/// the least and most mates of its bucket.
const group_sizes = [
  #("1 retail group-mate", 1, 1),
  #("2 to 4 retail group-mates", 2, 4),
  #("5 or more retail group-mates", 5, 1_000_000_000),
]

/// Whether a guess rests on the held weapon, not on the look share.
fn by_weapon(guess guess: Guess) -> Bool {
  case guess.basis {
    HeldWeapon(..) -> True
    LookShare(..) | SpeciesWord(..) | TurretRace -> False
  }
}

/// What a species line says of a guess that no retail page holds the family's attack for.
const weakest_mark = ", the weakest: no retail page holds this family's attack"

/// Whether a guess rests on the look share of the retail record.
fn by_look_share(guess guess: Guess) -> Bool {
  case guess.basis {
    LookShare(..) -> True
    HeldWeapon(..) | SpeciesWord(..) | TurretRace -> False
  }
}

/// The species of the family each line of a species guess names, in the order of the lines.
const species_in_order = [Spider, Gronyx, Frizlet, Squirg, Vind]

/// The words of a species for the coverage lines.
fn describe_species(species species: Species) -> String {
  case species {
    Spider -> "Spider"
    Gronyx -> "Gronyx"
    Frizlet -> "Frizlet"
    Squirg -> "Squirg"
    Vind -> "Vind"
  }
}

/// Whether no retail page holds the attack of the creature's family: every Vind, and a Squirg
/// only at the critter faction (Jim's decision of 2026-12-04: they keep their guess, marked and
/// counted apart).
fn weakest(species species: Species, class class: PunchClass) -> Bool {
  case species, class {
    Vind, _ -> True
    Squirg, Critter -> True
    Squirg, HostileOnSight | Squirg, StruckOnly -> False
    Spider, _ | Gronyx, _ | Frizlet, _ -> False
  }
}

/// The marks a species has a line for: a Squirg has one line unmarked and one marked.
fn weakest_flags(species species: Species) -> List(Bool) {
  case species {
    Squirg -> [False, True]
    Vind -> [True]
    Spider | Gronyx | Frizlet -> [False]
  }
}

/// The lines that count the guessed and punching creatures by basis and reason. A guessed
/// creature that holds only a special row, a guessed kill-named creature no player can
/// target, and a guessed creature whose stored auto attack is worth nothing to every caster are
/// counted on a line each by basis, not on the basis lines: the retail record's agreement with
/// the held weapon covers only creatures whose retail page lists an attack. Every creature that
/// punches is counted by its reason, and one that never punches (`SetAsideNoGuess`) on its own
/// lines.
pub fn report(
  derived derived: Derived,
  kill_named kill_named: Set(Int),
  class_of class_of: fn(Int) -> PunchClass,
) -> List(String) {
  let guesses_of = fn(apart) {
    list.filter(derived.guesses, fn(guess) { guess.apart == apart })
  }
  let spawns_of_guesses = fn(guesses: List(Guess)) {
    list.fold(guesses, 0, fn(sum, guess) { sum + guess.spawns })
  }
  let plain = guesses_of(None)
  let held_weapon = list.filter(plain, by_weapon)
  let guessed =
    "attack guess, guessed from the held weapon (a marked guess): "
    <> counts(
      creatures: list.length(held_weapon),
      spawns: spawns_of_guesses(held_weapon),
    )
  let looked =
    list.map(group_sizes, fn(size) {
      let #(label, least, most) = size
      let in_bucket =
        list.filter(plain, fn(guess) {
          case guess.basis {
            LookShare(mates:, ..) -> mates >= least && mates <= most
            HeldWeapon(..) | SpeciesWord(..) | TurretRace -> False
          }
        })
      "attack guess, guessed from the look share of the retail record (a marked guess), "
      <> label
      <> ": "
      <> counts(
        creatures: list.length(in_bucket),
        spawns: spawns_of_guesses(in_bucket),
      )
    })
  // The creatures that keep the punch and the ones that never strike are counted the same
  // way: one line for each reason, with and without a stored spawn.
  let by_reason = fn(punches: List(Punch), start: String) {
    list.fold(punches, dict.new(), fn(found, punch) {
      let line =
        describe_reason(reason: punch.reason)
        <> case punch.spawns {
          0 -> ", with no stored spawn"
          _ -> ""
        }
      dict.upsert(found, line, fn(held) {
        let #(creatures, spawns) = option.unwrap(held, #(0, 0))
        #(creatures + 1, spawns + punch.spawns)
      })
    })
    |> dict.to_list
    |> list.sort(fn(one, other) { string.compare(one.0, other.0) })
    |> list.map(fn(reason) {
      start
      <> reason.0
      <> ": "
      <> counts(creatures: reason.1.0, spawns: reason.1.1)
    })
  }
  let #(unarmed, still_punching) =
    list.partition(derived.punching, fn(punch) {
      case punch.reason {
        SetAsideNoGuess(..) -> True
        HasRow
        | Summoned
        | TakesNoPartInCombat
        | NoPlayerCanAttack
        | NoDisplayRowFor(..)
        | NotAWeapon
        | HammerScytheSpear(..)
        | NoSharedAttack(..)
        | NoRetailGroupMate
        | GroupHoldsSeveralSets
        | GuessRefused(..)
        | NoTurretSpell(..)
        | NoStrike(..) -> False
      }
    })
  // A creature with a row of its own strikes with that row, so it is no punch: its lines are
  // apart from the punch lines.
  let #(holding_a_row, punching_for_want_of_a_row) =
    list.partition(still_punching, fn(punch) { punch.reason == HasRow })
  let punching =
    by_reason(punching_for_want_of_a_row, "attack guess, still punching, ")
  let holding_a_row_lines = by_reason(holding_a_row, "attack guess, ")
  let never_punching = by_reason(unarmed, "attack guess, never punches, ")
  let never = by_reason(derived.no_strike, "attack guess, no strike, ")
  // A kill objective names some of them: a player must be able to target and kill those, so
  // this line is a split of the class lines, not a second count.
  let named_never =
    list.filter(derived.no_strike, fn(punch) {
      set.contains(kill_named, punch.creature_id)
    })
  let named_never_line =
    "attack guess, kill objective names them, no strike: "
    <> counts(
      creatures: list.length(named_never),
      spawns: list.fold(named_never, 0, fn(sum, punch) { sum + punch.spawns }),
    )
  // One line for each species and one for the turrets, with a stored spawn and with none: the
  // creatures of the plain guesses, which the weapon and look-share lines do not count. A
  // guess that no retail page holds the family's attack for is marked the weakest.
  let kin_line = fn(what: String, guesses: List(Guess), mark: String, none) {
    "attack guess, guessed from "
    <> what
    <> " (a marked guess"
    <> case none {
      True -> ", with no stored spawn"
      False -> ""
    }
    <> mark
    <> "): "
    <> counts(
      creatures: list.length(guesses),
      spawns: spawns_of_guesses(guesses),
    )
  }
  let kin_lines = fn(what: String, guesses: List(Guess), mark: String) {
    let #(without, with) =
      list.partition(guesses, fn(guess) { guess.spawns == 0 })
    [kin_line(what, with, mark, False), kin_line(what, without, mark, True)]
  }
  let species_lines =
    list.flat_map(species_in_order, fn(species) {
      list.flat_map(weakest_flags(species:), fn(marked) {
        kin_lines(
          "the species word " <> describe_species(species:),
          list.filter(plain, fn(guess) {
            guess.basis == SpeciesWord(species)
            && weakest(species:, class: class_of(guess.creature_id)) == marked
          }),
          case marked {
            True -> weakest_mark
            False -> ""
          },
        )
      })
    })
  let turret_lines =
    kin_lines(
      "the turret race",
      list.filter(plain, fn(guess) { guess.basis == TurretRace }),
      "",
    )
  // The creatures that punch for want of a guess, by the class their spawns' factions give
  // them. A creature with a row of its own, one that is only summoned, one that takes no part
  // in combat and one no player can attack is judged by a rule other than the guess, so it is
  // on no class line.
  let unguessed =
    list.filter(still_punching, fn(punch) {
      case punch.reason {
        HasRow | Summoned | TakesNoPartInCombat | NoPlayerCanAttack -> False
        NoDisplayRowFor(..)
        | NotAWeapon
        | HammerScytheSpear(..)
        | NoSharedAttack(..)
        | NoRetailGroupMate
        | GroupHoldsSeveralSets
        | GuessRefused(..)
        | NoStrike(..)
        | NoTurretSpell(..)
        | SetAsideNoGuess(..) -> True
      }
    })
  let class_lines =
    list.flat_map([HostileOnSight, StruckOnly, Critter], fn(class) {
      let of_class =
        list.filter(unguessed, fn(punch) {
          class_of(punch.creature_id) == class
        })
      let #(without, with) =
        list.partition(of_class, fn(punch) { punch.spawns == 0 })
      list.map([#("", with), #(", with no stored spawn", without)], fn(found) {
        "attack guess, still punching, class "
        <> describe_class(class:)
        <> " (a marked guess)"
        <> found.0
        <> ": "
        <> counts(
          creatures: list.length(found.1),
          spawns: list.fold(found.1, 0, fn(sum, punch) { sum + punch.spawns }),
        )
      })
    })
  let apart_lines = fn(label, apart) {
    let guesses = guesses_of(Some(apart))
    // A species or turret guess has a line only when a creature of the class rests on one, so
    // the lines of the other two bases stand as they did.
    let by_kin =
      list.filter(guesses, fn(guess) {
        !by_weapon(guess) && !by_look_share(guess)
      })
    list.map(
      list.flatten([
        [
          #("the held weapon", list.filter(guesses, by_weapon)),
          #(
            "the look share of the retail record",
            list.filter(guesses, by_look_share),
          ),
        ],
        case by_kin {
          [] -> []
          _ -> [#("the species word or the turret race", by_kin)]
        },
      ]),
      fn(basis) {
        "attack guess, "
        <> label
        <> ", guessed from "
        <> basis.0
        <> ", not counted on the basis lines: "
        <> counts(
          creatures: list.length(basis.1),
          spawns: spawns_of_guesses(basis.1),
        )
      },
    )
  }
  let no_spawn = list.filter(derived.guesses, fn(guess) { guess.spawns == 0 })
  let no_spawn_lines =
    list.map(
      [
        #("the held weapon", list.filter(no_spawn, by_weapon)),
        #(
          "the look share of the retail record",
          list.filter(no_spawn, by_look_share),
        ),
      ],
      fn(basis) {
        "attack guess, guessed from "
        <> basis.0
        <> ", every creature with no stored spawn, including those counted apart below: creatures "
        <> int.to_string(list.length(basis.1))
      },
    )
  list.flatten([
    [guessed],
    looked,
    species_lines,
    turret_lines,
    no_spawn_lines,
    punching,
    holding_a_row_lines,
    class_lines,
    never_punching,
    never,
    [named_never_line],
    apart_lines(
      "creatures whose stored auto attack is worth nothing to every caster",
      RowsWorthNothing,
    ),
    apart_lines("creatures that hold only a special row", SpecialsOnly),
    apart_lines(
      "creatures a kill objective names that no player can target",
      KillNamedUntargetable,
    ),
  ])
}

/// The coverage line for the creatures with no stored spawn that hold an attack row taken
/// from a retail page by name (`by_name` holds their ids): they are judged `HasRow`, so the
/// punch and guess lines leave them out, and this line is a split of the line of the
/// creatures that hold a row of their own.
pub fn by_name_report(
  derived derived: Derived,
  by_name by_name: Set(Int),
) -> List(String) {
  let held =
    list.filter(derived.punching, fn(punch) {
      punch.reason == HasRow && set.contains(by_name, punch.creature_id)
    })
  [
    "attack guess, of the creatures that hold an attack row of their own, the ones taken from their retail page by name (a marked row of the retail pages): "
    <> counts(
      creatures: list.length(held),
      spawns: list.fold(held, 0, fn(sum, punch) { sum + punch.spawns }),
    ),
  ]
}

/// What the rule leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Creatures with no attack row of their own",
      missing: "a creature that holds no weapon, holds an item that is not a weapon, holds a hammer, a scythe or a spear (the retail record agrees with their shared attack too seldom) or holds a weapon with no shared attack in the client's Spell4 text (a misc, wrench, psyblade, mace or scepter model, or a model with no folder) takes the one spell set the retail creatures of its look hold, when at least one retail creature shares its Creature2 display group and they all hold the same set. A creature whose look group holds no retail creature, or retail creatures holding two or more sets, and that is no prop, Jabbit or Splorg, still punches with the default kind's Spell4 5649, which is a marked guess as well: the client holds no attack for a creature and links no look to one, so the look share rests on the retail record (the stored retail_record rows of the creature_auto_attack table), and the coverage measure counts each creature that keeps the punch by reason. A creature whose only stored auto attack is a spell that gives every caster nothing (a stored auto attack that is worth nothing to every caster: every damage effect that applies at its difficulty has no stat parameter with a value and a multiplier of 0, or a base of 0 with no flat parameter either, as the one effect of Spell4 7504 has for five rifle holders) would strike for 0, so the row is set aside, and the creature takes the guess as a creature with no row does, by its held weapon, then its look share; when neither gives one it keeps the punch, but an untargetable creature that no kill objective names has no attack row then and never strikes, and the coverage measure counts it on its own line; a set aside row is no retail evidence either, so it gives no look share, and a look share that is worth 0 at the creature's own difficulty is refused, so the creature keeps the punch. The coverage measure counts these creatures on a line of their own, apart from the lines of their basis. A prop (a creature of race 37 or 269, or of archetype 29), a Jabbit (race 259) or a Splorg (race 260) that no guess reaches never strikes instead: the retail pages list no auto attack for props in 12 of 13 and for Jabbits and Splorgs in 11 of 11 matched creatures, and the client refuses an attack on a Friendly target, so the creature fights no one and a player can still attack and kill it; the coverage measure counts each such creature by class and splits off the ones a kill objective names. This is a marked guess of the retail pages, which are a sample. The shared attack a held weapon gives is a marked guess too, since the client links no weapon to a spell, and so is the look share, which has no vote or chain between groups. A creature that no weapon, look share or class reaches and that an attackable species word or a turret names takes its family's attack, a marked guess of the retail record: the client links no attack to a creature, and the retail pages list one for the family. The species word is Spider, Gronyx, Frizlet, Squirg or Vind, a whole word with an optional s, in the creature name or its description; Pell, Protector, Eldan, Augmentor and Lopp name no family and are refused. Spider takes Spell4 6651 and 6652, a ranged Spider (archetype 11) 35002, Gronyx 7267 and 7270, Frizlet 6909 and 6910, Squirg 32651 and Vind 339. A turret is a creature of race 267 and takes Spell4 23121 for archetype 13 or 14; a turret of another archetype keeps the punch, and the coverage measure counts it. no retail page holds this family's attack for Vind or the Squirg critter, so they are the weakest guesses and the coverage measure counts them apart. The coverage measure counts each family on its own line, and a creature that still punches by the class of its faction (hostile on sight, struck only or critter). A creature that a kill objective, or a click, collect or talk objective, names with no stored spawn is judged by its own faction like a spawned one, and is counted by its reason with no stored spawn. A creature that only a SummonPet effect names keeps the punch (a summoned player pet's real attack is a class spell) and is counted as summoned, with no stored spawn. A creature that no objective or summon names and no stored spawn stands is not read, since no run places it. A creature that an objective names and no stored spawn places takes the auto attacks and specials of its retail page by name when every page of the name lists the same spells, in any zone: the import writes them as rows marked retail_page_by_name (a marked guess of the retail record, since the client holds no attack for a creature and links no page to one, so the name and the retail page by name are the evidence), and the load reads them like any stored row, so the creature holds a row and no guess or punch is counted for it; the coverage measure counts these creatures on a line of their own. When the pages of the name list different spells, even one tier apart, no row is written; the same holds when the pages of the name list no auto attack or special the load takes, when no page holds the name, and when the client gives the creature no name. Such a creature keeps its guess or the punch, and the import report names each one with its reason and its pages. A creature that already holds a row of another source keeps it alone, and a creature that gains a stored spawn gives up its by-name rows for the rows of the name-and-world rule",
    ),
  ]
}
