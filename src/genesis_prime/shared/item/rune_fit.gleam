//// Whether a rune fits a slot of an item, and which of the runes an item holds still do.
////
//// ```
//// item's stored word and ids ─▶ fitting ─▶ rune ids, in slot order
////                                 │
//// rune row, item row, slot type ─▶ fits
//// ```
////
//// - **A rune** is an Item2 row of family 33 that is not a proxy (`0x14040f1b0`).
//// - **It fits** a slot of an item when the item is not a proxy, the rune's equipped slot
////   flags are 0 or share a bit with the item's, the rune's required item level is at most
////   the item's power level (a crafted item's is its core's), a PvP rune is in a PvP item,
////   a rune with Item2.flags bit 11 is in an item that is not PvP, and the rune's crafting
////   group mask holds the slot type's bit (`0x14040f1b0`, `0x14040f2b0`). A Fusion slot
////   takes any rune whose mask is not 0.
//// - **A rune's mask** is that of its one property, 0x7f for a rune with none
////   (`0x14040e460`). The load refuses a rune with two, whose mask would depend on their
////   shares.
//// - **A rune that no longer fits**, as after a table change, stays in its slot and counts
////   for nothing, and so does a second copy of a rune of a set (`0x14040cba0`).

import genesis_prime/data/table/id.{Item2Id, UnitProperty2Id}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item_rune_instance
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_property.{type ItemPropertyError}
import genesis_prime/shared/item/item_stat_kind
import genesis_prime/shared/item/sent_words
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// The Item2Family of runes.
const rune_family = 33

/// The slot type that takes any element.
const fusion = 7

/// The crafting group mask of a rune with no property: every element.
const every_group = 0x7F

/// Item2.flags bit 11: a rune no PvP item takes.
const no_pvp_item_flag = 0x800

/// Whether the row is a rune.
pub fn is_rune(item: Item2) -> Bool {
  item.item2_family_id == rune_family && !item_property.is_proxy(item)
}

/// Whether the rune is one of a set, which an item holds once (`0x14040cba0`).
pub fn of_set(tables tables: table_store.Tables, rune rune: Item2) -> Bool {
  case item_rune_instance.get(tables:, id: item2.item_rune_instance_id(rune)) {
    Ok(row) -> row.item_set_id != 0 && row.item_set_power != 0
    Error(Nil) -> False
  }
}

/// Whether the rune has a spell, on equip or on activation: an item takes one such rune
/// (`0x14059ccb0`).
pub fn has_spell(tables tables: table_store.Tables, rune rune: Item2) -> Bool {
  case item_special.get(tables:, id: item2.item_special_id00(rune)) {
    Ok(special) ->
      special.spell4_id_on_equip != 0 || special.spell4_id_on_activate != 0
    Error(Nil) -> False
  }
}

/// Whether `rune` fits a slot of the type `slot_type` in the item of the row `host`,
/// built with `crafted`.
pub fn fits(
  tables tables: table_store.Tables,
  rune rune: Item2,
  host host: Item2,
  crafted crafted: option.Option(store.Crafted),
  slot_type slot_type: Int,
) -> Result(Bool, ItemPropertyError) {
  use <- bool.guard(
    when: !is_rune(rune) || item_property.is_proxy(host),
    return: Ok(False),
  )
  use host_flags <- result.try(item_property.equipped_slot_flags(
    tables:,
    item2_id: host.id,
  ))
  use level <- result.try(
    item_property.level_row(tables:, item: host, crafted:)
    |> result.map_error(item_property.NoRow(table: "Item2", id: _)),
  )
  use mask <- result.map(group_mask(tables:, rune:))
  let slot_fits =
    rune.equipped_slot_flags == 0
    || int.bitwise_and(rune.equipped_slot_flags, host_flags) != 0
  let pvp_host = item_property.is_pvp(host)
  let pvp_fits = case item_property.is_pvp(rune) {
    True -> pvp_host
    False ->
      !pvp_host || int.bitwise_and(rune.flags, no_pvp_item_flag) == 0
  }
  slot_fits
  && rune.required_item_level <= level.power_level
  && pvp_fits
  && takes(mask:, slot_type:)
}

fn takes(mask mask: Int, slot_type slot_type: Int) -> Bool {
  case slot_type == fusion {
    True -> mask != 0
    False ->
      int.bitwise_and(mask, int.bitwise_shift_left(1, slot_type - 1)) != 0
  }
}

/// The elements whose slots take the rune, a bit each.
fn group_mask(
  tables tables: table_store.Tables,
  rune rune: Item2,
) -> Result(Int, ItemPropertyError) {
  use properties <- result.try(properties(tables:, rune:))
  case properties {
    [] -> Ok(every_group)
    [property_id, ..] ->
      item_property.crafting_groups_of(tables:, property_id:)
  }
}

/// The properties the rune's ItemStat gives.
fn properties(
  tables tables: table_store.Tables,
  rune rune: Item2,
) -> Result(List(Int), ItemPropertyError) {
  use kinds <- result.map(item_property.stat_entries_of(
    tables:,
    item2_id: rune.id,
  ))
  list.filter_map(kinds, fn(kind) {
    item_stat_kind.property_of(kind)
    |> result.map(fn(property) {
      let UnitProperty2Id(property_id) = property
      property_id
    })
  })
}

/// The runes `item` holds that fit their slots, in slot order, a rune of a set once. An
/// item that holds none has none.
pub fn fitting(
  tables tables: table_store.Tables,
  item item: HeldItem,
) -> Result(List(Int), ItemPropertyError) {
  case item.words.runes {
    None -> Ok([])
    Some(runes) -> {
      use host <- result.try(row(tables:, item2_id: item.item2_id.value))
      let types = sent_words.rune_types(word: runes.slot_word)
      list.zip(types, runes.rune_item_ids)
      |> list.filter(fn(slot) { slot.1 != 0 })
      |> list.try_fold([], fn(held, slot) {
        let #(slot_type, rune_id) = slot
        use rune <- result.try(row(tables:, item2_id: rune_id))
        use fits <- result.map(fits(
          tables:,
          rune:,
          host:,
          crafted: item.words.crafted,
          slot_type:,
        ))
        let second =
          of_set(tables:, rune:) && list.contains(held, rune_id)
        case fits && !second {
          True -> [rune_id, ..held]
          False -> held
        }
      })
      |> result.map(list.reverse)
    }
  }
}

fn row(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Item2, ItemPropertyError) {
  item2.get(tables:, id: Item2Id(item2_id))
  |> result.replace_error(item_property.NoRow(table: "Item2", id: item2_id))
}

/// The load's check that no rune of the tables has two properties.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "Item2",
      column: "itemStatId",
      to_table: "the one property of a rune",
      missing: fn(tables) {
        item2.all(tables)
        |> list.filter(fn(rune) {
          is_rune(rune)
          && case properties(tables:, rune:) {
            Ok([_, _, ..]) -> True
            // A rune whose ItemStat is missing fails the load by its own check.
            Ok(_) | Error(_) -> False
          }
        })
        |> list.map(fn(rune) { rune.id })
      },
    ),
  ]
}
