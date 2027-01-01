//// What a player's worn items give: the properties, the item visuals and the weapon,
//// worked out from the items held at location 0 and from nothing else. The connection
//// works the gear out at entry and after each equip, unequip, swap or delete of a
//// worn item, and writes it into its player's `unit/state.State`
//// (genesis_prime/character/world_entry). The module is pure.
////
//// ```
//// held items ─▶ of_items ─▶ Gear ─▶ bases(level) ─▶ unit_properties.rebased ─▶ 0x93a
////                             ├────▶ visuals ──────▶ look.rebased ───────────▶ 0x933
////                             └────▶ weapon ───────▶ the cast's weapon check
//// ```
////
//// - **Only location 0 counts**: an item in a bag or the bank gives nothing
////   (`opcode.0x262.worn_visuals`).
//// - **A broken item**, one with no durability left, stays worn: it keeps its look and stays
////   the weapon, and gives no properties and no equip spell until it is repaired
////   (`durability.is_broken`).
//// - **An item the reader refuses is worn and shown and gives no properties**; it is
////   listed in `unread` with its reason, which the connection logs once.
//// - **A worn item's runes** add their own properties to the item's, each rune that fits
////   its slot (`rune_fit.fitting`); an item that gives nothing gives nothing of its runes,
////   and a rune that is not read is listed in `unread` under its own Item2.
//// - **Its runes' spells and set bonuses** follow its runes (`rune_effects`): a broken item
////   and an item that gives nothing give none, which is the server's guess. A set spell two
////   items or sets give stands once, at the higher level.
//// - **A set's property bonus** is applied where the worn stats are summed (`bases`,
////   `max_health`): its offset is added, then its factor multiplied.
//// - **The equip spells** are those the worn items' specials name, each with its item, in the
////   order the items are worn (bag index), an exact repeat listed once. No other rule decides
////   between items that name one spell: the 19 spells several items name are each named by
////   items of one ItemSlot (Item2Type 53 is ItemSlot 43; types 3, 10 and 17 ItemSlot 3; types
////   45, 46, 48, 51, 79 and 204 ItemSlot 20), so two worn items never name one spell at once;
////   were two worn, each would stand as a cast of its own, at its own level. A second shield's
////   spell is listed beside its first's, though its properties are not given; the client's move
////   check lets one shield be worn, so no worn set holds two.
//// - **A second shield gives nothing**: its properties would share the first's, so it is
////   listed in `unread` as `TwoShields`; the client's move check lets one shield be worn.
//// - **An item with no display is not drawn**, and neither is one whose display or
////   display source the tables lack a row for; the latter is listed in `undrawn` with
////   its reason, which the connection logs once (`worn_visual`).
//// - **Max health** is CreatureLevel's Base Health at the level plus the worn items'
////   (`player.level1_base_health`).
//// - **The gear properties** are 7, 35, 36 and 42, and 41, 175, 176 and 178 from a
////   shield; with no shield worn the four shield properties are their UnitProperty2
////   defaults (`player.level1_gear_properties`, `UnitProperty2.client_value`). Every
////   other property an item's budget may give is its default plus the worn items'
////   budget values, so taking an item off returns it to the default. BaseFocusPool (5)
////   is one of them, with the class's own base pool added (`bases`), so a healer's
////   maximum Focus is that pool plus what its items give.
//// - **Base combat properties:** 27, at every level and with any gear
////   (`player_combat_bases`): CreatureLevel row 101's values, and the base multi-hit
////   chance and size bezgelor gives a player, each the server's guess
////   (`player.base_combat_properties`).

import genesis_prime/data/gap
import genesis_prime/data/table/creature_level
import genesis_prime/data/table/id.{
  type Item2Id, type UnitProperty2Id, CreatureLevelId, Item2Id, UnitProperty2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldCostume, type HeldItem}
import genesis_prime/shared/combat/shield as shared_shield
import genesis_prime/shared/creature/creature_columns
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/durability
import genesis_prime/shared/item/item_property.{
  type ItemProperties, type ItemPropertyError, Shield,
}
import genesis_prime/shared/item/rune_effects
import genesis_prime/shared/item/rune_fit
import genesis_prime/shared/item/worn_gear.{
  type SetSpell, EquipSpell, Gear, SetSpell,
}
import genesis_prime/shared/item/worn_visual
import genesis_prime/shared/spell/equip_spell
import genesis_prime/shared/unit/unit_properties
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The bag index of the primary weapon slot, WeaponPrimary, bit 16: an item is moved
/// there only when its equipped slot flags hold the weapon bit
/// (`item_property.is_weapon`, `genesis_prime/character/item/equip_requirement`), so the item
/// held there is the weapon.
const weapon_bag_index = 16

/// What the worn items give (genesis_prime/shared/item/worn_gear).
pub type Gear =
  worn_gear.Gear

/// The gear of the items held at location 0 among `items`, for a wearer of this level:
/// a level-scaled item reads every curve at it.
pub fn of_items(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  level level: Int,
) -> Gear {
  of_dressed(tables:, items:, level:, costume: None)
}

/// The gear of `of_items`, drawn under the costume worn.
pub fn of_dressed(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  level level: Int,
  costume costume: Option(HeldCostume),
) -> Gear {
  let worn =
    list.filter(items, fn(item) { item.location == bank_place.worn_location })
    |> list.sort(fn(first, second) {
      int.compare(first.bag_index, second.bag_index)
    })
  let working =
    list.filter(worn, fn(item) { !durability.is_broken(tables:, item:) })
  let #(read, unread_runes) =
    list.map(working, fn(item) {
      let #(fitting, runes, unread) = rune_properties(tables:, item:, level:)
      let result =
        item_property.of_item(
          tables:,
          item2_id: item.item2_id.value,
          random_stats: item.words.random_stats,
          crafted: item.words.crafted,
          level:,
        )
        |> result.try(fn(own) { item_property.sum(items: [own, ..runes]) })
      #(#(item, fitting, result), unread)
    })
    |> list.unzip
  let #(kept, unread) = keep_one_shield(read:)
  let #(given, given_runes) = list.unzip(kept)
  let effects =
    list.map(given_runes, fn(runes) { rune_effects.of_item(tables:, runes:) })
  let unread = list.append(unread, list.flatten(unread_runes))
  let assert Ok(properties) = item_property.sum(items: given)
    as "at most one shield is kept, so the items sum"
  let seen =
    worn_visual.of_items(
      tables:,
      item2_ids: list.map(worn, fn(item) { item.item2_id }),
    )
    |> worn_visual.dressed(tables:, worn: _, costume:)
  let visuals =
    list.map(seen.drawn, fn(drawn) { worn_visual.item_visual(drawn.visual) })
  let undrawn = seen.undrawn
  let weapon =
    list.find(worn, fn(item) { item.bag_index == weapon_bag_index })
    |> result.map(fn(item) { item.item2_id })
    |> option.from_result
  let equip_spells =
    list.filter_map(working, fn(item) {
      equip_spell.of_item(tables:, item2_id: item.item2_id.value)
      |> option.map(fn(spell4_id) {
        EquipSpell(spell4_id:, item2_id: item.item2_id)
      })
      |> option.to_result(Nil)
    })
    |> list.unique
  let rune_spells =
    list.flat_map(effects, fn(item) { item.rune_spells }) |> list.unique
  let set_spells =
    once_each(spells: list.flat_map(effects, fn(item) { item.set_spells }))
  let set_changes = list.flat_map(effects, fn(item) { item.set_changes })
  Gear(
    properties:,
    visuals:,
    weapon:,
    unread:,
    undrawn:,
    equip_spells:,
    rune_spells:,
    set_spells:,
    set_changes:,
  )
}

/// Each set spell once, at the highest level a set gives it, where it is first given.
fn once_each(spells spells: List(SetSpell)) -> List(SetSpell) {
  list.map(spells, fn(spell) {
    let level =
      list.fold(spells, spell.level, fn(level, other) {
        case other.spell4_id == spell.spell4_id {
          True -> int.max(level, other.level)
          False -> level
        }
      })
    SetSpell(..spell, level:)
  })
  |> list.unique
}

/// The runes that fit `item` in slot order, what each of them gives, and each rune that is
/// not read with its reason: the properties of the rune's own row, whatever item holds it
/// (`0x14040cba0`).
fn rune_properties(
  tables tables: table_store.Tables,
  item item: HeldItem,
  level level: Int,
) -> #(List(Int), List(ItemProperties), List(#(Item2Id, ItemPropertyError))) {
  case rune_fit.fitting(tables:, item:) {
    Error(error) -> #([], [], [#(item.item2_id, error)])
    Ok(runes) -> {
      let #(given, unread) =
        list.map(runes, fn(rune_id) {
          item_property.of_item(
            tables:,
            item2_id: rune_id,
            random_stats: 0,
            crafted: None,
            level:,
          )
          |> result.map_error(fn(error) { #(Item2Id(rune_id), error) })
        })
        |> result.partition
      #(runes, list.reverse(given), list.reverse(unread))
    }
  }
}

/// What each worn item that gives something gives, with its runes, and each that gives
/// nothing with its reason: an item the reader refuses, and a second shield, whose
/// properties would share the first's.
fn keep_one_shield(
  read read: List(
    #(HeldItem, List(Int), Result(ItemProperties, ItemPropertyError)),
  ),
) -> #(List(#(ItemProperties, List(Int))), List(#(Item2Id, ItemPropertyError))) {
  let #(kept, unread, _) =
    list.fold(read, #([], [], False), fn(so_far, one) {
      let #(kept, unread, has_shield) = so_far
      let #(item, runes, result) = one
      case result {
        Error(error) -> #(kept, [#(item.item2_id, error), ..unread], has_shield)
        Ok(properties) ->
          case properties.shield, has_shield {
            Some(_), True -> #(
              kept,
              [#(item.item2_id, item_property.TwoShields), ..unread],
              has_shield,
            )
            Some(_), False -> #([#(properties, runes), ..kept], unread, True)
            None, _ -> #([#(properties, runes), ..kept], unread, has_shield)
          }
      }
    })
  #(list.reverse(kept), list.reverse(unread))
}

/// Why a player's maximum health cannot be worked out.
pub type HealthError {
  /// CreatureLevel has no row for the level.
  NoCreatureLevel(level: Int)
  /// CreatureLevel has no row 101, or one too short, so the player's base combat properties
  /// (`player_combat_bases`) cannot be read.
  NoBaseCombatRow
}

/// The text that tells why, for the log.
pub fn describe(error error: HealthError) -> String {
  case error {
    NoCreatureLevel(level:) ->
      "CreatureLevel has no row for level "
      <> int.to_string(level)
      <> ", so the player's maximum health is unknown"
    NoBaseCombatRow ->
      "CreatureLevel has no row 101 with the columns of the player's base combat properties, so the player's base chances are unknown"
  }
}

/// A player's maximum health at `level` with this gear: the Base Health of
/// CreatureLevel's row of the level plus the gear's, changed by the set bonuses of property
/// 7 (`with_set_changes`), rounded once. `NoCreatureLevel` when the table has no row for the
/// level.
pub fn max_health(
  tables tables: table_store.Tables,
  gear gear: Gear,
  level level: Int,
) -> Result(Int, HealthError) {
  creature_level.get(tables:, id: CreatureLevelId(level))
  |> result.map(fn(row) {
    float.round(with_set_changes(
      gear:,
      property: unit_properties.base_health,
      value: row.unit_property_value07 +. gear.properties.base_health,
    ))
  })
  |> result.replace_error(NoCreatureLevel(level:))
}

/// `value` as the set bonuses of `property` leave it: their offsets added, then their
/// factors multiplied.
fn with_set_changes(
  gear gear: Gear,
  property property: UnitProperty2Id,
  value value: Float,
) -> Float {
  let changes =
    list.filter(gear.set_changes, fn(change) { change.property == property })
  let added =
    list.fold(changes, value, fn(sum, change) { sum +. change.offset })
  list.fold(changes, added, fn(product, change) { product *. change.factor })
}

/// The base of each property the gear sets at `level`: 7, 35, 36 and 42, and the four
/// shield properties, which are their UnitProperty2 defaults when no shield is worn,
/// then each property an item's budget may give (`item_property.budget_properties`), in
/// id order, at its default plus what the worn items give; BaseFocusPool (5) also holds
/// `focus_pool`, the base pool of the player's class in points (0 for a class that holds
/// no Focus), so taking a worn item off returns it to that base, then the 27 base combat
/// properties (`player_combat_bases`), then each property a set bonus may change that none
/// of these holds, at its default; every base but 7, which `max_health` has changed, is as
/// the set bonuses leave it (`with_set_changes`).
/// `NoCreatureLevel` when the table has no Base Health row for the level, `NoBaseCombatRow` when it has no row 101.
pub fn bases(
  tables tables: table_store.Tables,
  gear gear: Gear,
  level level: Int,
  focus_pool focus_pool: Float,
) -> Result(List(#(UnitProperty2Id, Float)), HealthError) {
  use health <- result.try(max_health(tables:, gear:, level:))
  use combat <- result.map(
    player_combat_bases(tables:)
    |> result.replace_error(NoBaseCombatRow),
  )
  let defaults = unit_properties.defaults(tables:)
  let properties = gear.properties
  let #(capacity, mitigation, regen, reboot) = case properties.shield {
    Some(Shield(capacity_max:, mitigation_max:, regen_percent:, reboot_time_ms:)) -> #(
      capacity_max,
      mitigation_max,
      regen_percent,
      int.to_float(reboot_time_ms),
    )
    None -> #(
      default_of(defaults:, id: unit_properties.shield_capacity_max),
      default_of(defaults:, id: unit_properties.shield_mitigation_max),
      default_of(defaults:, id: unit_properties.shield_regen_percent),
      default_of(defaults:, id: unit_properties.shield_reboot_time),
    )
  }
  let fixed =
    [
      #(7, int.to_float(health)),
      #(35, properties.assault_rating),
      #(36, properties.support_rating),
      #(41, capacity),
      #(42, properties.armor),
      #(175, mitigation),
      #(176, regen),
      #(178, reboot),
    ]
    |> list.map(fn(pair) { #(UnitProperty2Id(pair.0), pair.1) })
  let budget =
    list.map(item_property.budget_properties(tables:), fn(property_id) {
      #(
        property_id,
        default_of(defaults:, id: property_id)
          +. result.unwrap(dict.get(properties.budget, property_id), 0.0)
          +. case property_id == unit_properties.focus_pool {
          True -> focus_pool
          False -> 0.0
        },
      )
    })
  let held = list.flatten([fixed, budget, combat])
  let set_only =
    list.filter_map(rune_effects.bonus_properties(tables:), fn(property_id) {
      case list.key_find(held, property_id) {
        Ok(_) -> Error(Nil)
        Error(Nil) -> Ok(#(property_id, default_of(defaults:, id: property_id)))
      }
    })
  list.append(held, set_only)
  |> list.map(fn(base) {
    let #(property_id, value) = base
    case property_id == unit_properties.base_health {
      True -> base
      False -> #(
        property_id,
        with_set_changes(gear:, property: property_id, value:),
      )
    }
  })
}

/// The 27 UnitProperty2 ids of a player's base combat properties, in id order:
/// BaseAvoidChance, BaseCritChance, the mitigation, strikethrough and critical deflect
/// bases (101 to 105), the base multi-hit size (112), the mitigation offsets and the other
/// bases of the character sheet's rows and the damage taken offsets (144 to 158, with the
/// base multi-hit chance, 154), the glance chance, the crowd control duration and the PvP
/// offsets (164 to 167), the glance amount and BaseVigor (195, 196). None is worth
/// anything per point, so none is an item budget property, and the gear sets none of them
/// (`player.base_combat_properties`).
const player_combat_ids = [
  101, 102, 103, 104, 105, 112, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153,
  154, 155, 156, 157, 158, 164, 165, 166, 167, 195, 196,
]

/// A player's base multi-hit chance (154): 5 percent, bezgelor's value, this server's
/// marked guess. CreatureLevel row 101 holds 0, and the client holds no player base.
const player_multi_hit_chance = 0.05

/// A player's base multi-hit size (112): an extra hit of 30 percent of the blow,
/// bezgelor's value, this server's marked guess, as `player_multi_hit_chance` is.
const player_multi_hit_size = 0.3

/// The base of each of a player's 27 base combat properties, in id order. Each but the two
/// multi-hit ones is the value of CreatureLevel row 101 at the column of the id less 100, the
/// row the client reads for properties 100 and above whatever the level (`0x1404585c0`):
/// 0.05 for BaseAvoidChance (101) and BaseCritChance (102), 1.0 for CCDurationModifier (165),
/// 0.0 for the others. The server's guess: the client reads CreatureLevel only for a creature
/// and scales it by the creature's archetype, difficulty and tier, none of which a player has,
/// so a player takes the row's value alone. The multi-hit chance (154) and size (112) are the
/// guesses above (`player.base_combat_properties`). `Error` when the table has no row 101.
pub fn player_combat_bases(
  tables tables: table_store.Tables,
) -> Result(List(#(UnitProperty2Id, Float)), Nil) {
  use row <- result.try(creature_level.get(
    tables:,
    id: CreatureLevelId(unit_properties.high_property_creature_level),
  ))
  let columns = creature_columns.level_values(row:)
  list.try_map(player_combat_ids, fn(property) {
    let from_row = fn() {
      list.drop(columns, property - 100)
      |> list.first
    }
    case property {
      112 -> Ok(player_multi_hit_size)
      154 -> Ok(player_multi_hit_chance)
      _ -> from_row()
    }
    |> result.map(fn(base) { #(UnitProperty2Id(property), base) })
  })
}

/// The worn shield's capacity, which is stat 20 of the player's unit when it is created:
/// none with no shield worn (`player.level1_gear_properties`).
pub fn shield_capacity(gear gear: Gear) -> Option(Int) {
  option.map(gear.properties.shield, fn(shield) {
    shared_shield.maximum_of(property: shield.capacity_max)
  })
}

/// One warning for each worn item `gear` lists unread or undrawn that `known`, the gear
/// the player wore before, does not list: the item and why it gives no properties or no
/// drawing. `None` at entry, where nothing is known yet.
pub fn warnings(gear gear: Gear, known known: Option(Gear)) -> List(String) {
  let #(known_unread, known_undrawn) = case known {
    Some(before) -> #(before.unread, before.undrawn)
    None -> #([], [])
  }
  let unread =
    new_items(items: gear.unread, known: known_unread)
    |> list.map(fn(unread) {
      let #(item2_id, error) = unread
      "the worn item "
      <> int.to_string(item2_id.value)
      <> " gives no properties: "
      <> item_property.describe(error:)
    })
  let undrawn =
    new_items(items: gear.undrawn, known: known_undrawn)
    |> list.map(fn(undrawn) {
      worn_visual.describe_undrawn(item2_id: undrawn.0, error: undrawn.1)
    })
  list.append(unread, undrawn)
}

/// The items of `items` that `known` does not list.
fn new_items(
  items items: List(#(Item2Id, reason)),
  known known: List(#(Item2Id, reason)),
) -> List(#(Item2Id, reason)) {
  let known_ids = list.map(known, fn(item) { { item.0 }.value })
  list.filter(items, fn(item) { !list.contains(known_ids, { item.0 }.value) })
}

/// The UnitProperty2 defaultValue of a property the player's rules read; the load
/// refuses tables without its row (genesis_prime/shared/unit/unit_properties).
fn default_of(
  defaults defaults: List(#(UnitProperty2Id, Float)),
  id id: UnitProperty2Id,
) -> Float {
  let assert Ok(default) = list.key_find(defaults, id)
    as "the load checks that UnitProperty2 has the rows of the shield and set bonus properties"
  default
}

/// What the gear's properties do not do that the client's rows ask for.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Player base combat properties",
      missing: "a player's 27 base combat properties are CreatureLevel row 101's values with no archetype, difficulty or tier factor, but for the base multi-hit chance (5 percent) and size (30 percent), which are bezgelor's values; each is the server's guess: the client gives a creature those factors and a player none, and no retail record of a player's base chances was found; ids 100 and above other than the 27 stay at their UnitProperty2 defaults for a player",
    ),
    gap.Entry(
      area: "Rune set bonuses",
      missing: "two factors on one property, from the same set in two items or from two sets, are multiplied, which is the server's guess: the client shows each bonus and has no rule that joins them",
    ),
  ]
}
