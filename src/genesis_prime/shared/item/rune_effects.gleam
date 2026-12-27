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
  ItemSpecialId, Spell4Id, UnitProperty2Id,
}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item_rune_instance
import genesis_prime/data/table/item_set.{type ItemSet}
import genesis_prime/data/table/item_set_bonus.{type ItemSetBonus}
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/unit_property2
import genesis_prime/shared/item/item_property.{type ItemPropertyError}
import genesis_prime/shared/item/worn_gear.{
  type EquipSpell, type PropertyChange, type SetSpell, EquipSpell,
  PropertyChange, SetSpell,
}
import genesis_prime/shared/unit/unit_properties
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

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
  let rows =
    list.map(runes, fn(rune_id) {
      let assert Ok(row) = item2.get(tables:, id: Item2Id(rune_id))
        as "a rune that fits has an Item2 row: the fit read it"
      row
    })
  let rune_spells =
    list.filter_map(rows, fn(rune) {
      case special_spell(tables:, row: rune) {
        Ok(Some(spell4_id)) ->
          Ok(EquipSpell(spell4_id:, item2_id: Item2Id(rune.id)))
        Ok(None) | Error(_) -> Error(Nil)
      }
    })
  let reached =
    list.fold(rows, [], fn(held, rune) { with_rune(tables:, held:, rune:) })
    |> list.flat_map(fn(held) {
      let assert Ok(set) = item_set.get(tables:, id: ItemSetId(held.set_id))
        as "the load checks that each rune instance's set has a row"
      list.map(bonuses_of(tables:, set:), fn(bonus) { #(bonus, held) })
    })
    |> list.filter(fn(pair) { { pair.0 }.required_power <= { pair.1 }.power })
  let set_spells =
    list.filter_map(reached, fn(pair) {
      let #(bonus, held) = pair
      case bonus.spell4_id {
        0 -> Error(Nil)
        spell4_id -> Ok(SetSpell(spell4_id:, level: held.level))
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

/// `held` with the rune's power merged into its set, at the end when the set is new.
fn with_rune(
  tables tables: table_store.Tables,
  held held: List(Held),
  rune rune: Item2,
) -> List(Held) {
  case item_rune_instance.get(tables:, id: item2.item_rune_instance_id(rune)) {
    Ok(row) if row.item_set_id != 0 && row.item_set_power != 0 -> {
      let new =
        Held(
          set_id: row.item_set_id,
          power: row.item_set_power,
          level: rune.power_level,
        )
      case list.any(held, fn(one) { one.set_id == new.set_id }) {
        False -> list.append(held, [new])
        True ->
          list.map(held, fn(one) {
            case one.set_id == new.set_id {
              False -> one
              True -> {
                let power = one.power + new.power
                let assert Ok(level) =
                  int.divide(
                    one.level * one.power + new.level * new.power,
                    power,
                  )
                  as "a set's power is above 0"
                Held(..one, power:, level:)
              }
            }
          })
      }
    }
    Ok(_) | Error(Nil) -> held
  }
}

/// The equip spell an item row's special names (`ItemSpecial.spell4IdOnEquip`), or none; a
/// special row the table lacks behind a non-zero `itemSpecialId00` is an error.
pub fn special_spell(
  tables tables: table_store.Tables,
  row row: Item2,
) -> Result(Option(Int), ItemPropertyError) {
  case row.item_special_id00 {
    0 -> Ok(None)
    special_id ->
      case item_special.get(tables:, id: ItemSpecialId(special_id)) {
        Error(Nil) ->
          Error(item_property.NoRow(table: "ItemSpecial", id: special_id))
        Ok(special) if special.spell4_id_on_equip == 0 -> Ok(None)
        Ok(special) -> Ok(Some(special.spell4_id_on_equip))
      }
  }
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

/// The bonus rows a set names, in column order.
fn bonuses_of(
  tables tables: table_store.Tables,
  set set: ItemSet,
) -> List(ItemSetBonus) {
  list.filter_map(bonus_columns(set:), fn(id) {
    case id.value {
      0 -> Error(Nil)
      _ -> {
        let assert Ok(bonus) = item_set_bonus.get(tables:, id:)
          as "the load checks that each bonus a set names has a row"
        Ok(bonus)
      }
    }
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
  let lacking = fn(ids: List(Int), held: fn(Int) -> Bool) {
    list.filter(ids, fn(id) { id != 0 && !held(id) })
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
          case item_set.get(tables:, id: ItemSetId(id)) {
            Ok(_) -> True
            Error(Nil) -> False
          }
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
          case item_set_bonus.get(tables:, id: ItemSetBonusId(id)) {
            Ok(_) -> True
            Error(Nil) -> False
          }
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
          case spell4.get(tables:, id: Spell4Id(id)) {
            Ok(_) -> True
            Error(Nil) -> False
          }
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
          id < unit_properties.client_property_slots
          && case unit_property2.get(tables:, id: UnitProperty2Id(id)) {
            Ok(_) -> True
            Error(Nil) -> False
          }
        })
      },
    ),
  ]
}
