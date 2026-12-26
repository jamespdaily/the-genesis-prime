//// What a character holds on entering the world, from the client's tables: the
//// whole Novice set worn at once, the weapon, one ability per level-1 spell of
//// its class, and the gear's properties. The client grants none of it (the
//// server sends it), so the server reads the rows the client keeps for it.
////
//// ```
//// CharacterCreation (start 4, enabled) ─▶ a set per class and faction:
////      its items ─▶ item_property ─▶ the gear's properties, each piece's bag index
////      its items ─▶ worn_visual ─▶ what is drawn on the wearer
//// SpellLevel (class, level 1, no prerequisite) ─▶ Spell4 ─▶ Spell4Base ids
//// Class (the first innate slot) ─▶ the innate (genesis_prime/shared/spell/innate)
//// both, once, when the tables load ─▶ Loadouts ─▶ of(class, faction)
//// ```
////
//// - **The set** is the PreTutorial CharacterCreation row (characterCreationStartEnum
////   4) of the character's class and faction: the first row of the pair, in id
////   order, since its other rows differ only in race and sex
////   (`Item2.novice_set`). Every class and faction a player can make has one,
////   or the load fails. A character with a Novice set wears all of it at entry:
////   a server choice.
//// - **The weapon** is the set's item whose equipped slot flags hold WeaponPrimary,
////   bit 16 (0x10000), and it is equipped in slot 16: the item's slot index is
////   the bit's (`0x1403afb10`, `lua.ActionBarFrame.InitializeBars`).
//// - **The armor** is the set's other items, each held at the bag index of the
////   lowest bit of its equipped slot flags (`ItemSlot.equippedSlotFlags`,
////   GetSlot 0x140418a50): the chest 0, legs 1, shoulder 3, feet 4, hands 5 and
////   the shield 15.
//// - **The visuals** are the items drawn on the wearer, by slot: one per armor
////   piece and the weapon (genesis_prime/shared/item/worn_visual); the shield has none.
//// - **The abilities** are the class's SpellLevel rows of level 1 with no
////   prerequisite, in id order, each as the Spell4Base id of its Spell4 row
////   (`SpellLevel.spell4Id`). They are the action bar's.
//// - **The later abilities** are the class's SpellLevel rows above level 1 with no
////   prerequisite, or whose prerequisite's only condition asks for an AMP (type 227), by level
////   then id, each with the level that gives it and the AMP that gates it, if any
////   (`SpellLevel.spell4Id.no_prerequisite`, `prerequisite.gating_amp`);
////   genesis_prime/shared/spell/ability_book holds the ones a level has reached. A row whose
////   Prerequisite row is missing fails the load. The innate's base is in none of them.
//// - **The innate** is the class's first innate slot (genesis_prime/shared/spell/innate). The
////   ability bag holds its active spell's Spell4Base after the abilities, at the index
////   the abilities number (3): the innate button finds the spell by its base in the bag
////   (`lua.ActionBarFrame.ActionBarInnate`, `0x14077dfa0`), and it is in no action set
////   (`opcode.0x19d`). A class whose innate has the base of one of its abilities fails
////   the load.
//// - **The set's properties** add the items in bag index order, the order the worn gear adds them
////   in (genesis_prime/shared/item/gear): the 32-bit additions of the client's entry give other bits
////   in another order (0x14040db30).
//// - **The set's properties and visuals** are what a new character's Novice items give; the
////   connection reads a player's gear from the items it holds (genesis_prime/shared/item/gear),
////   and the set is what character creation saves there.

import genesis_prime/data/table/character_creation.{type CharacterCreation}
import genesis_prime/data/table/creature_level
import genesis_prime/data/table/id.{
  type ClassId, type EldanAugmentationId, type Item2Id, type Spell4BaseId,
  ClassId, CreatureLevelId, Item2Id, PrerequisiteId, Spell4BaseId, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell_level.{type SpellLevel}
import genesis_prime/shared/item/item_property.{
  type ItemProperties, type ItemPropertyError,
}
import genesis_prime/shared/item/worn_visual.{
  type WornVisual, type WornVisualError,
}
import genesis_prime/shared/player/level
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/innate.{type Innate}
import genesis_prime/shared/unit/unit_properties
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}

/// A character's loadout: the weapon and the slot it is equipped in, the armor
/// pieces and shield with their slots, what is drawn of them and the weapon,
/// the abilities as Spell4Base ids in bar order, the abilities a later level
/// gives, the class's innate, if it holds one, and what the gear gives.
pub type Loadout {
  Loadout(
    weapon: Item2Id,
    weapon_slot: Int,
    armor: List(Equipped),
    visuals: List(WornVisual),
    abilities: List(Spell4BaseId),
    later: List(Unlock),
    innate: Option(Innate),
    properties: ItemProperties,
  )
}

/// An ability a class gains above level 1: the Spell4Base id and the SpellLevel
/// row's `characterLevel` that gives it, and the AMP whose pick makes it available, when
/// the row's prerequisite asks for one (type 227).
pub type Unlock {
  Unlock(level: Int, base: Spell4BaseId, gate: Option(EldanAugmentationId))
}

/// A SpellLevel row above level 1 that is a class ability (no prerequisite) or one an AMP
/// gates, with that AMP: the rows every class's later abilities and the plans of them are
/// chosen from (`later_rows`).
pub type Later {
  Later(row: SpellLevel, gate: Option(EldanAugmentationId))
}

/// A SpellLevel row names a Prerequisite row the table lacks, so the row's gate cannot be read.
pub type MissingPrerequisite {
  MissingPrerequisite(spell_level_id: Int, prerequisite_id: Int)
}

/// A sentence that says why, naming the table and both rows.
pub fn describe_missing_prerequisite(
  error error: MissingPrerequisite,
) -> String {
  "the table Prerequisite has no row "
  <> int.to_string(error.prerequisite_id)
  <> ", which SpellLevel row "
  <> int.to_string(error.spell_level_id)
  <> " names"
}

/// An item held equipped, at location 0, and the bag index it is held at.
pub type Equipped {
  Equipped(item: Item2Id, bag_index: Int)
}

/// The loadout of each class and faction, built once when the tables load.
type Loadouts {
  Loadouts(by_set: Dict(#(Int, Int), Loadout))
}

/// The CharacterCreation start enum of the Novice (PreTutorial) rows
/// (`Item2.novice_set`).
const novice_start = 4

/// The item columns of a CharacterCreation row, in order, but for the empty ones.
pub fn items_of(row row: CharacterCreation) -> List(Int) {
  [
    row.item_id0,
    row.item_id01,
    row.item_id02,
    row.item_id03,
    row.item_id04,
    row.item_id05,
    row.item_id06,
    row.item_id07,
    row.item_id08,
    row.item_id09,
    row.item_id010,
    row.item_id011,
    row.item_id012,
    row.item_id013,
    row.item_id014,
    row.item_id015,
  ]
  |> list.filter(fn(item) { item != 0 })
}

/// The loadouts as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`); a row a formula reads that the
/// tables lack, or a class and faction a player can make with no set, fails the
/// load. `left_out` names the Spell4 ids of the later abilities no loadout holds
/// (genesis_prime/root/table_loader/derivation); an error of it fails the load.
pub fn derivation(
  left_out left_out: fn(table_store.Tables) -> Result(Set(Int), Nil),
) -> table_store.Derivation {
  table_store.derivation(key: loadouts_key, build: fn(tables) {
    use left_out <- result.try(
      left_out(tables)
      |> result.replace_error(
        "the abilities the spell plans leave out cannot be listed, because the plans do not build",
      ),
    )
    build(tables, left_out)
    |> result.map_error(fn(error) { describe(error:) })
  })
}

/// Why the loadouts cannot be built from the tables, each a missing row or an
/// item the formulas do not read.
type LoadoutError {
  /// An item's properties cannot be given.
  ItemFailed(error: ItemPropertyError)
  /// An item's visual cannot be given.
  VisualFailed(error: WornVisualError)
  /// An item has no equipped slot flag below bit 31, so no bag index.
  NoEquippedSlot(item2_id: Int)
  /// GameFormula row 145, the highest level, is missing.
  NoHighestLevel
  /// CreatureLevel has no row for a level a character can have.
  NoCreatureLevel(level: Int)
  /// No level is the experience a CharacterCreation row starts with. The client's
  /// tables never give it: the largest CharacterCreation xp, 26,360,090, is the
  /// minXpForLevel of XpPerLevel record 50, GameFormula 145's highest level, and
  /// the load checks that row and every record before it.
  NoLevelForExperience(creation_id: Int, experience: Int)
  /// A row a player can make has no Novice set for its class and faction.
  NoNoviceSet(creation_id: Int, class_id: Int, faction_id: Int)
  /// A Novice set holds no weapon.
  NoWeapon(creation_id: Int)
  /// A class has no level-1 SpellLevel row without a prerequisite.
  NoAbilities(class_id: Int)
  /// A SpellLevel row names a Spell4 row the table lacks.
  NoSpell(spell_level_id: Int, spell4_id: Int)
  /// A class's innate cannot be held (genesis_prime/shared/spell/innate).
  InnateFailed(error: innate.InnateError)
  /// A SpellLevel row's gate cannot be read.
  GateFailed(error: MissingPrerequisite)
}

/// A sentence that says why, naming the table and the row, for the message the
/// server stops with.
fn describe(error error: LoadoutError) -> String {
  case error {
    ItemFailed(error:) -> item_property.describe(error:)
    VisualFailed(error:) -> worn_visual.describe(error:)
    NoEquippedSlot(item2_id:) ->
      "the item "
      <> int.to_string(item2_id)
      <> " has no equipped slot flag below bit 31, so no bag index"
    NoHighestLevel -> "the table GameFormula has no row 145"
    NoCreatureLevel(level:) ->
      "the table CreatureLevel has no row " <> int.to_string(level)
    NoLevelForExperience(creation_id:, experience:) ->
      "no level is the experience "
      <> int.to_string(experience)
      <> ", which CharacterCreation row "
      <> int.to_string(creation_id)
      <> " starts with"
    NoNoviceSet(creation_id:, class_id:, faction_id:) ->
      "the table CharacterCreation has no PreTutorial row for class "
      <> int.to_string(class_id)
      <> " faction "
      <> int.to_string(faction_id)
      <> ", which row "
      <> int.to_string(creation_id)
      <> " makes"
    NoWeapon(creation_id:) ->
      "CharacterCreation row "
      <> int.to_string(creation_id)
      <> " holds no weapon: no item is equipped in WeaponPrimary"
    NoAbilities(class_id:) ->
      "the table SpellLevel has no level-1 row without a prerequisite for class "
      <> int.to_string(class_id)
    NoSpell(spell_level_id:, spell4_id:) ->
      "the table Spell4 has no row "
      <> int.to_string(spell4_id)
      <> ", which SpellLevel row "
      <> int.to_string(spell_level_id)
      <> " names"
    InnateFailed(error:) -> innate.describe(error:)
    GateFailed(error:) -> describe_missing_prerequisite(error:)
  }
}

const loadouts_key: table_store.DerivedKey(Loadouts) =
  table_store.DerivedKey("Loadouts")

/// The CharacterCreation rows a player can pick: enabled and not costume-only. Every reader of
/// the character a player can make (the loadouts, the contract tracks, the equip sweep) takes
/// its rows from here.
pub fn playable_rows(
  tables tables: table_store.Tables,
) -> List(CharacterCreation) {
  character_creation.all(tables)
  |> list.filter(fn(row) { row.enabled && !row.costume_only })
}

fn build(
  tables: table_store.Tables,
  left_out: Set(Int),
) -> Result(Loadouts, LoadoutError) {
  let playable = playable_rows(tables:)
  let novice =
    list.filter(playable, fn(row) {
      row.character_creation_start_enum == novice_start
    })
  use Nil <- result.try(health_rows(tables:))
  use innates <- result.try(
    innate.held(tables:) |> result.map_error(InnateFailed),
  )
  use later <- result.try(later_rows(tables:) |> result.map_error(GateFailed))
  use sets <- result.try(
    list.try_fold(novice, dict.new(), fn(sets, row) {
      let key = #(row.class_id, row.faction_id)
      case dict.has_key(sets, key) {
        True -> Ok(sets)
        False ->
          build_set(
            tables:,
            later:,
            left_out:,
            row:,
            innate: dict.get(innates, row.class_id) |> option.from_result,
          )
          |> result.map(dict.insert(sets, key, _))
      }
    }),
  )
  use Nil <- result.try(
    list.try_each(playable, fn(row) {
      case dict.has_key(sets, #(row.class_id, row.faction_id)) {
        True -> Ok(Nil)
        False ->
          Error(NoNoviceSet(
            creation_id: row.id,
            class_id: row.class_id,
            faction_id: row.faction_id,
          ))
      }
    }),
  )
  Ok(Loadouts(by_set: sets))
}

/// Every level a character can have, 1 to the highest level, has a CreatureLevel
/// row, which `gear.max_health` reads, and so has the row properties 100 and above
/// read, which gives a player its base combat properties
/// (`gear.player_combat_bases`).
fn health_rows(tables tables: table_store.Tables) -> Result(Nil, LoadoutError) {
  use highest <- result.try(
    level.highest_level(tables)
    |> result.replace_error(NoHighestLevel),
  )
  use Nil <- result.try(
    creature_level.get(
      tables:,
      id: CreatureLevelId(unit_properties.high_property_creature_level),
    )
    |> result.replace(Nil)
    |> result.replace_error(NoCreatureLevel(
      level: unit_properties.high_property_creature_level,
    )),
  )
  int.range(from: 1, to: highest + 1, with: Ok(Nil), run: fn(checked, level) {
    use Nil <- result.try(checked)
    case creature_level.get(tables:, id: CreatureLevelId(level)) {
      Ok(_) -> Ok(Nil)
      Error(Nil) -> Error(NoCreatureLevel(level:))
    }
  })
}

fn build_set(
  tables tables: table_store.Tables,
  later rows: List(Later),
  left_out left_out: Set(Int),
  row row: CharacterCreation,
  innate held: Option(Innate),
) -> Result(Loadout, LoadoutError) {
  let items = items_of(row:)
  use level <- result.try(
    level.for_experience(tables:, experience: row.xp)
    |> result.replace_error(NoLevelForExperience(
      creation_id: row.id,
      experience: row.xp,
    )),
  )
  use read <- result.try(
    list.try_map(items, fn(item) {
      item_property.of_item(
        tables:,
        item2_id: item,
        random_stats: 0,
        crafted: None,
        level:,
      )
      |> result.map(fn(properties) { #(item, properties) })
    })
    |> result.map_error(ItemFailed),
  )
  use weapon <- result.try(weapon_of(tables:, row:, items:))
  use armor <- result.try(armor_of(tables:, items:, weapon: weapon.0))
  use properties <- result.try(
    list.append(armor, [Equipped(item: Item2Id(weapon.0), bag_index: weapon.1)])
    |> list.sort(fn(first, second) {
      int.compare(first.bag_index, second.bag_index)
    })
    |> list.filter_map(fn(worn) { list.key_find(read, { worn.item }.value) })
    |> item_property.sum
    |> result.map_error(ItemFailed),
  )
  use visuals <- result.try(visuals_of(tables:, items:))
  use abilities <- result.try(abilities_of(tables:, class_id: row.class_id))
  use later <- result.try(later_of(
    tables:,
    rows:,
    class_id: row.class_id,
    left_out:,
  ))
  use Nil <- result.try(case held {
    Some(held) ->
      innate.not_an_ability(
        class_id: row.class_id,
        innate: held,
        abilities: list.append(
          abilities,
          list.map(later, fn(unlock) { unlock.base }),
        ),
      )
      |> result.map_error(InnateFailed)
    None -> Ok(Nil)
  })
  Ok(Loadout(
    weapon: Item2Id(weapon.0),
    weapon_slot: weapon.1,
    armor:,
    visuals:,
    abilities:,
    later:,
    innate: held,
    properties:,
  ))
}

/// The set's items that are not its weapon, each with the bag index of its
/// equipped slot flags' lowest bit, in bag order.
fn armor_of(
  tables tables: table_store.Tables,
  items items: List(Int),
  weapon weapon: Int,
) -> Result(List(Equipped), LoadoutError) {
  list.filter(items, fn(item) { item != weapon })
  |> list.try_map(fn(item) {
    use flags <- result.try(
      item_property.equipped_slot_flags(tables:, item2_id: item)
      |> result.map_error(ItemFailed),
    )
    item_property.equipped_slot_index(slot_flags: flags)
    |> result.replace_error(NoEquippedSlot(item2_id: item))
    |> result.map(fn(bag_index) { Equipped(item: Item2Id(item), bag_index:) })
  })
  |> result.map(
    list.sort(_, fn(first, second) {
      int.compare(first.bag_index, second.bag_index)
    }),
  )
}

/// The visual of each of the set's items that is drawn, by slot.
fn visuals_of(
  tables tables: table_store.Tables,
  items items: List(Int),
) -> Result(List(WornVisual), LoadoutError) {
  let worn = worn_visual.of_items(tables:, item2_ids: list.map(items, Item2Id))
  case worn.undrawn {
    [] -> Ok(list.map(worn.drawn, fn(drawn) { drawn.visual }))
    [#(_, error), ..] -> Error(VisualFailed(error))
  }
}

/// The set's weapon and the slot it is equipped in: the item whose equipped slot
/// flags hold WeaponPrimary, and the index of that flag's bit.
fn weapon_of(
  tables tables: table_store.Tables,
  row row: CharacterCreation,
  items items: List(Int),
) -> Result(#(Int, Int), LoadoutError) {
  use flagged <- result.try(
    list.try_map(items, fn(item) {
      item_property.equipped_slot_flags(tables:, item2_id: item)
      |> result.map(fn(flags) { #(item, flags) })
    })
    |> result.map_error(ItemFailed),
  )
  case list.find(flagged, fn(pair) { item_property.is_weapon(pair.1) }) {
    Ok(#(item, flags)) ->
      item_property.equipped_slot_index(slot_flags: flags)
      |> result.replace_error(NoEquippedSlot(item2_id: item))
      |> result.map(fn(slot) { #(item, slot) })
    Error(Nil) -> Error(NoWeapon(creation_id: row.id))
  }
}

/// Whether a SpellLevel row is a class's ability with no prerequisite, which the
/// level of the row gives (`SpellLevel.spell4Id.no_prerequisite`).
pub fn is_class_ability(row row: SpellLevel) -> Bool {
  row.prerequisite_id == 0
}

/// Whether a SpellLevel row is a class's ability at level 1 with no
/// prerequisite, which a character holds from the start.
pub fn is_level_one_ability(row row: SpellLevel) -> Bool {
  row.character_level == 1 && is_class_ability(row:)
}

fn abilities_of(
  tables tables: table_store.Tables,
  class_id class_id: Int,
) -> Result(List(Spell4BaseId), LoadoutError) {
  let rows =
    spell_level.all(tables)
    |> list.filter(fn(row) {
      row.class_id == class_id && is_level_one_ability(row:)
    })
  use <- bool.guard(rows == [], Error(NoAbilities(class_id:)))
  list.try_map(rows, base_of(tables:, row: _))
}

/// The SpellLevel rows above level 1 that are a class's ability with no prerequisite or one an
/// AMP gates (`gate_of`), each with its gate, in table order. A row whose Prerequisite row is
/// missing is the error. The one choice of later abilities, which the loadout's bag
/// and the plans both read.
pub fn later_rows(
  tables tables: table_store.Tables,
) -> Result(List(Later), MissingPrerequisite) {
  spell_level.all(tables)
  |> list.filter(fn(row) { row.character_level > 1 })
  |> list.try_fold([], fn(found, row) {
    use gate <- result.map(gate_of(tables:, row:))
    case is_class_ability(row:), gate {
      True, _ -> [Later(row:, gate: None), ..found]
      False, Some(_) -> [Later(row:, gate:), ..found]
      False, None -> found
    }
  })
  |> result.map(list.reverse)
}

/// The SpellLevel rows an AMP gates, each with that AMP: the later rows whose prerequisite's
/// only condition is type 227 with comparison 1 (`prerequisite.gating_amp`). The one reading of
/// which row an AMP unlocks.
pub fn gated_rows(
  tables tables: table_store.Tables,
) -> Result(List(#(SpellLevel, EldanAugmentationId)), MissingPrerequisite) {
  use rows <- result.map(later_rows(tables:))
  list.filter_map(rows, fn(later) {
    case later.gate {
      Some(amp) -> Ok(#(later.row, amp))
      None -> Error(Nil)
    }
  })
}

/// The class's later abilities among these rows, by level then SpellLevel id, without the
/// spells the plans leave out.
fn later_of(
  tables tables: table_store.Tables,
  rows rows: List(Later),
  class_id class_id: Int,
  left_out left_out: Set(Int),
) -> Result(List(Unlock), LoadoutError) {
  list.filter(rows, fn(later) {
    later.row.class_id == class_id
    && !set.contains(left_out, later.row.spell4_id)
  })
  |> list.sort(fn(first, second) {
    int.compare(first.row.character_level, second.row.character_level)
    |> order.break_tie(int.compare(first.row.id, second.row.id))
  })
  |> list.try_map(fn(later) {
    base_of(tables:, row: later.row)
    |> result.map(Unlock(
      level: later.row.character_level,
      base: _,
      gate: later.gate,
    ))
  })
}

/// The AMP whose pick makes the SpellLevel row's ability available: the one the row's
/// prerequisite asks for when its only condition is type 227 (`prerequisite.gating_amp`); none
/// for a row with no prerequisite or a prerequisite of another kind. A Prerequisite row the table
/// lacks is the error.
fn gate_of(
  tables tables: table_store.Tables,
  row row: SpellLevel,
) -> Result(Option(EldanAugmentationId), MissingPrerequisite) {
  case row.prerequisite_id {
    0 -> Ok(None)
    prerequisite_id ->
      prerequisite_table.get(tables:, id: PrerequisiteId(prerequisite_id))
      |> result.map(fn(found) { prerequisite.gating_amp(row: found) })
      |> result.replace_error(MissingPrerequisite(
        spell_level_id: row.id,
        prerequisite_id:,
      ))
  }
}

fn base_of(
  tables tables: table_store.Tables,
  row row: SpellLevel,
) -> Result(Spell4BaseId, LoadoutError) {
  spell4.get(tables:, id: Spell4Id(row.spell4_id))
  |> result.replace_error(NoSpell(
    spell_level_id: row.id,
    spell4_id: row.spell4_id,
  ))
  |> result.map(fn(spell) { Spell4BaseId(spell.spell4_base_id_base_spell) })
}

/// The loadout of a class and faction, or `Error(Nil)` for a pair no
/// CharacterCreation row of the Novice start has, which the load refuses for a
/// pair a player can make.
pub fn of(
  tables tables: table_store.Tables,
  class_id class_id: ClassId,
  faction_id faction_id: Int,
) -> Result(Loadout, Nil) {
  let Loadouts(by_set:) = table_store.derived(tables:, key: loadouts_key)
  let ClassId(class_id) = class_id
  dict.get(by_set, #(class_id, faction_id))
}

/// The guid of the ability item a character holds at a bag index of the ability
/// location (4): the character above bit 41, the location (9 bits) in bits 32
/// to 40 and the bag index (32 bits) below, so no two ability slots of a
/// character, and no two characters, share one. Ability items are not saved:
/// the client keeps only the low 32 bits of an ability's guid and reads it by
/// slot (`opcode.0x111.ability_guid`). Every other held item has the guid its
/// saved row was given.
pub fn item_guid(
  character_number character_number: Int,
  location location: Int,
  bag_index bag_index: Int,
) -> Int {
  int.bitwise_shift_left(character_number, 41)
  + int.bitwise_shift_left(location, 32)
  + bag_index
}

/// A sentence that says why a join is refused for want of a Novice set, for the log.
pub fn describe_missing(
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> String {
  "no Novice set holds class "
  <> int.to_string(class_id)
  <> " and faction "
  <> int.to_string(faction_id)
}
