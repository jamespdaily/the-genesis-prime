//// What the runes of one worn item give beside their stats: the equip spells of its spell
//// runes, and each set bonus that the item's power of a set reaches, a spell or a property
//// change.
////
//// ```
//// runes that fit (rune_fit.fitting) ─┬─▶ ItemSpecial.spell4IdOnEquip ──▶ rune spells
////                                    └─▶ ItemRuneInstance set and power ─▶ per set: power, level
////                                             ItemSet ─▶ ItemSetBonus, requiredPower <= power
////                                                          ├─▶ spell4Id ──▶ set spells
////                                                          └─▶ property ──▶ set changes
//// ```
////
//// - **A set's power counts inside one item**: the client lists one entry for each (item,
////   set) and never adds two items (`0x14041b190`).
//// - **Every bonus reached is active**, not only the highest (`0x140677330`).
//// - **A set's level** folds that set's runes in slot order, level = (level x power + rune
////   level x rune power) / total power, rounded down at each rune (`0x14040c0b0`). A rune's
////   level is its Item2.powerLevel; the server scales no player's level.
//// - **A property bonus** has an offset, added, or a scalar, a factor, and the other is 0
////   (`ItemSetBonus`).

import genesis_prime/data/table/id.{
  type ItemSetBonusId, type UnitProperty2Id, Item2Id, ItemSetBonusId, ItemSetId,
  Spell4Id, UnitProperty2Id,
}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item_rune_instance
import genesis_prime/data/table/item_set.{type ItemSet}
import genesis_prime/data/table/item_set_bonus.{type ItemSetBonus}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/unit_property2
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/rune_fit
import genesis_prime/shared/item/worn_gear.{
  type EquipSpell, type PropertyChange, type SetSpell, EquipSpell,
  PropertyChange, SetSpell,
}
import genesis_prime/shared/unit/unit_properties
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// What the runes of one item give.
pub type ItemEffects {
  ItemEffects(
    rune_spells: List(EquipSpell),
    set_spells: List(SetSpell),
    set_changes: List(PropertyChange),
  )
}

/// A set's power and level in one item.
type Held {
  Held(set_id: Int, power: Int, level: Int)
}

/// What `runes`, the runes of one item that fit it in slot order, give
/// (`rune_fit.fitting`).
pub fn of_item(
  tables tables: table_store.Tables,
  runes runes: List(Int),
) -> ItemEffects {
  // A rune that fits has its Item2 row, and the load checks that each set, bonus and
  // special row named is there, so none of these lookups leaves a row out.
  let rows =
    list.filter_map(runes, fn(rune_id) {
      item2.get(tables:, id: Item2Id(rune_id))
    })
  let rune_spells =
    list.filter_map(rows, fn(rune) {
      case item_property.spell_on_equip(tables:, row: rune) {
        Ok(Some(spell4_id)) ->
          Ok(EquipSpell(spell4_id:, item2_id: Item2Id(rune.id)))
        Ok(None) | Error(_) -> Error(Nil)
      }
    })
  let reached =
    sets_held(tables:, runes: rows)
    |> list.flat_map(fn(held) {
      case item_set.get(tables:, id: ItemSetId(held.set_id)) {
        Ok(set) ->
          bonuses_of(tables:, set:)
          |> list.filter(fn(bonus) { bonus.required_power <= held.power })
          |> list.map(fn(bonus) { #(bonus, held.level) })
        Error(Nil) -> []
      }
    })
  let set_spells =
    list.filter_map(reached, fn(pair) {
      let #(bonus, level) = pair
      case bonus.spell4_id {
        0 -> Error(Nil)
        spell4_id -> Ok(SetSpell(spell4_id:, level:))
      }
    })
  let set_changes =
    list.filter_map(reached, fn(pair) {
      let #(bonus, _) = pair
      case bonus.unit_property2_id {
        0 -> Error(Nil)
        property ->
          Ok(
            PropertyChange(
              property: UnitProperty2Id(property),
              offset: bonus.offset,
              factor: case bonus.scalar == 0.0 {
                True -> 1.0
                False -> bonus.scalar
              },
            ),
          )
      }
    })
  ItemEffects(rune_spells:, set_spells:, set_changes:)
}

/// Each set of `runes` once, in the order its first rune is held, its runes merged in slot
/// order.
fn sets_held(
  tables tables: table_store.Tables,
  runes runes: List(Item2),
) -> List(Held) {
  let each =
    list.filter_map(runes, fn(rune) {
      use row <- result.map(rune_fit.set_of(tables:, rune:))
      Held(
        set_id: row.item_set_id,
        power: row.item_set_power,
        level: rune.power_level,
      )
    })
  list.map(each, fn(one) { one.set_id })
  |> list.unique
  |> list.filter_map(fn(set_id) {
    list.filter(each, fn(one) { one.set_id == set_id })
    |> list.reduce(merged)
  })
}

/// A set's power and level with one more of its runes, the level rounded down
/// (`0x14040c0b0`).
fn merged(held: Held, rune: Held) -> Held {
  let power = held.power + rune.power
  let level = { held.level * held.power + rune.level * rune.power } / power
  Held(..held, power:, level:)
}

/// The bonus ids of a set's twelve columns, 0 for none.
fn bonus_columns(set set: ItemSet) -> List(ItemSetBonusId) {
  [
    item_set.item_set_bonus_id00(set),
    item_set.item_set_bonus_id01(set),
    item_set.item_set_bonus_id02(set),
    item_set.item_set_bonus_id03(set),
    item_set.item_set_bonus_id04(set),
    item_set.item_set_bonus_id05(set),
    item_set.item_set_bonus_id06(set),
    item_set.item_set_bonus_id07(set),
    item_set.item_set_bonus_id08(set),
    item_set.item_set_bonus_id09(set),
    item_set.item_set_bonus_id10(set),
    item_set.item_set_bonus_id11(set),
  ]
}

/// The bonus rows a set names, in column order: a column holding 0 names none.
fn bonuses_of(
  tables tables: table_store.Tables,
  set set: ItemSet,
) -> List(ItemSetBonus) {
  list.filter_map(bonus_columns(set:), fn(id) {
    item_set_bonus.get(tables:, id:)
  })
}

/// The bonus rows the sets of the tables name.
fn named_bonuses(tables tables: table_store.Tables) -> List(ItemSetBonus) {
  list.flat_map(item_set.all(tables), fn(set) { bonuses_of(tables:, set:) })
}

/// The Spell4 ids the bonuses of the tables' sets name, each once.
pub fn bonus_spells(tables tables: table_store.Tables) -> List(Int) {
  named_bonuses(tables:)
  |> list.map(fn(bonus) { bonus.spell4_id })
  |> list.filter(fn(id) { id != 0 })
  |> list.unique
}

/// The properties the bonuses of the tables' sets change, each once, in id order.
pub fn bonus_properties(
  tables tables: table_store.Tables,
) -> List(UnitProperty2Id) {
  named_bonuses(tables:)
  |> list.map(fn(bonus) { bonus.unit_property2_id })
  |> list.filter(fn(id) { id != 0 })
  |> list.unique
  |> list.sort(int.compare)
  |> list.map(UnitProperty2Id)
}

/// The load's checks that the rows a rune's set reaches exist: the ItemSet row of each
/// ItemRuneInstance that names a set, the ItemSetBonus row of each bonus a set names, and
/// the Spell4 and UnitProperty2 rows each ItemSetBonus names, the property one the client
/// has a slot for (`unit_properties.client_property_slots`).
pub fn requirements() -> List(table_store.Requirement) {
  let lacking = fn(ids: List(Int), lacks: fn(Int) -> Bool) {
    list.filter(ids, fn(id) { id != 0 && lacks(id) })
  }
  [
    table_store.Requirement(
      from_table: "ItemRuneInstance",
      column: "itemSetId",
      to_table: "ItemSet",
      missing: fn(tables) {
        item_rune_instance.all(tables)
        |> list.map(fn(row) { row.item_set_id })
        |> lacking(fn(id) {
          result.is_error(item_set.get(tables:, id: ItemSetId(id)))
        })
      },
    ),
    table_store.Requirement(
      from_table: "ItemSet",
      column: "itemSetBonusId00 to itemSetBonusId11",
      to_table: "ItemSetBonus",
      missing: fn(tables) {
        item_set.all(tables)
        |> list.flat_map(fn(set) {
          list.map(bonus_columns(set:), fn(id) { id.value })
        })
        |> lacking(fn(id) {
          result.is_error(item_set_bonus.get(tables:, id: ItemSetBonusId(id)))
        })
      },
    ),
    table_store.Requirement(
      from_table: "ItemSetBonus",
      column: "spell4Id",
      to_table: "Spell4",
      missing: fn(tables) {
        item_set_bonus.all(tables)
        |> list.map(fn(row) { row.spell4_id })
        |> lacking(fn(id) {
          result.is_error(spell4.get(tables:, id: Spell4Id(id)))
        })
      },
    ),
    table_store.Requirement(
      from_table: "ItemSetBonus",
      column: "unitProperty2Id",
      to_table: "UnitProperty2",
      missing: fn(tables) {
        item_set_bonus.all(tables)
        |> list.map(fn(row) { row.unit_property2_id })
        |> lacking(fn(id) {
          id >= unit_properties.client_property_slots
          || result.is_error(unit_property2.get(
            tables:,
            id: UnitProperty2Id(id),
          ))
        })
      },
    ),
  ]
}
