//// The two words an item a character holds is sent with: the random-stat word and the rune
//// slot word. Only armor and weapons have rune slots (0x14040efb0), and the client builds no
//// rune data for one whose random-stat word is of version 0 (0x14040bd50,
//// `opcode.0x111.rune_words`), so those two families are always sent version 1. Version 1
//// with no choice still counts as no random stats (0x14040e6d0). A crafted item is sent
//// the word of its chosen properties, its power core, the multipliers of its sockets'
//// charges and its maker, and has the rune slots of its core's power level.
////
//// An item whose slots or runes were changed is sent the word stored with them, and the
//// runes' ids.
////
//// ```
//// random-stat word, u64    the stored word; armor or a weapon with none stored is sent
////                          version 1 with no choice
////
//// rune slot word, u32
////   bits 0..2     bonus slots, 0
////   bits 3..5     slots added to the item (0x14040bcd0)
////   bit  6        0
////   bits 7+3i..9+3i   the type of slot i, 1 to 6 an element, 7 fusion
////
//// counted slots = min(has, can have, 8), 0 below the power level of GameFormula 1024
////   has       ItemRuneInstance.definedSocketCount, else ItemQuality.defaultRunes
////   can have  ItemRuneInstance.socketCountMax when not 0, else ItemQuality.maxRunes
//// ```
////
//// The types are chosen as the client's own roll chooses them (0x14040eed0): a slot the
//// item's ItemRuneInstance row types keeps that type, and every other slot is an element.

import genesis_prime/data/message/float32
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  type Item2Id, type ItemQualityId, GameFormulaId, UnitProperty2Id,
}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item_quality.{type ItemQuality}
import genesis_prime/data/table/item_rune_instance
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/unit_property2
import genesis_prime/platform/digest
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/random_stat_word
import genesis_prime/shared/tradeskill/circuit
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The GameFormula row whose dataint01 is the lowest power level with rune slots (0x14040efb0).
const rune_level_formula = 1024

/// The most slots the client counts (0x14040efb0).
const most_slots = 8

/// The types an ItemRuneInstance row gives a slot, and what is taken off one for the type the
/// word carries, 1 to 7 (0x14040f320).
const first_defined_type = 7

const last_defined_type = 13

const defined_type_offset = 6

/// The slot types that are elements, which a slot the row leaves open or a roll may get,
/// never fusion (0x14040eed0).
pub const elements = [1, 2, 3, 4, 5, 6]

/// The slot type that takes any element.
pub const fusion = 7

/// The two words, the power core, the multipliers as 32-bit float bits and the maker, as an
/// item message carries them: 0, no multiplier and 0 for an item no one crafted.
pub type SentWords {
  SentWords(
    random_stats: Int,
    rune_slots: Int,
    /// The Item2 id of the rune in each slot, 0 in an empty one; none for an item whose
    /// slots and runes were never changed.
    rune_item_ids: List(Int),
    core_item2_id: Int,
    multipliers: List(Int),
    crafter_character_id: Int,
  )
}

/// What an ability, which holds none of these, is sent with.
pub const none =
  SentWords(
    random_stats: 0,
    rune_slots: 0,
    rune_item_ids: [],
    core_item2_id: 0,
    multipliers: [],
    crafter_character_id: 0,
  )

/// The five multipliers of a message that always carries five: those of `sent`, or 1.0.
pub fn five_multipliers(sent sent: SentWords) -> #(Int, Int, Int, Int, Int) {
  let whole = float32.to_bits(1.0)
  let at = fn(entry) {
    list.drop(sent.multipliers, entry) |> list.first |> result.unwrap(whole)
  }
  #(at(0), at(1), at(2), at(3), at(4))
}

/// The load's checks that the rows the words read exist: the GameFormula row, and the
/// ItemQuality row of each armor and weapon.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the lowest power level with rune slots",
      id: rune_level_formula,
    ),
    table_store.Requirement(
      from_table: "Item2",
      column: "itemQualityId",
      to_table: "ItemQuality",
      missing: fn(tables) {
        item2.all(tables)
        |> list.filter(fn(item) {
          item_property.is_armor_or_weapon(family: item.item2_family_id)
          && result.is_error(item_quality.get(
            tables:,
            id: item2.item_quality_id(item),
          ))
        })
        |> list.map(fn(item) { item.item_quality_id })
      },
    ),
  ]
}

/// What the held item `item_guid` of the Item2 `item2_id` with the stored `words` is sent with.
pub fn of(
  tables tables: table_store.Tables,
  item2_id item2_id: Item2Id,
  item_guid item_guid: Int,
  words words: store.ItemWords,
) -> SentWords {
  let item = case item2.get(tables:, id: item2_id) {
    Ok(item) -> item
    // The load cannot check this: the id comes from the character's saved items. One without
    // a row is broken saved data, and it stops the player's process.
    Error(Nil) -> panic as "a held item's Item2 row is missing"
  }
  let sent = case words.crafted {
    None -> SentWords(..none, random_stats: words.random_stats)
    Some(crafted) -> of_crafted(tables:, crafted:)
  }
  use <- bool.guard(
    when: !item_property.is_armor_or_weapon(family: item.item2_family_id),
    return: sent,
  )
  let level = power_level(tables:, item:, crafted: words.crafted)
  let #(rune_slots, rune_item_ids) = case words.runes {
    // A changed item is sent the word stored with its runes, which names its slots.
    Some(runes) -> #(runes.slot_word, runes.rune_item_ids)
    None -> #(rune_slots(tables:, item:, level:, item_guid:), [])
  }
  SentWords(
    ..sent,
    random_stats: random_stat_word.versioned(word: sent.random_stats),
    rune_slots:,
    rune_item_ids:,
  )
}

/// What a crafted item's own values give the messages. The load cannot check the ids, which
/// come from the character's saved items: a property with no row is broken saved data, and it
/// stops the player's process.
fn of_crafted(
  tables tables: table_store.Tables,
  crafted crafted: store.Crafted,
) -> SentWords {
  let named =
    list.all(crafted.property_ids, fn(property_id) {
      property_id == 0
      || result.is_ok(unit_property2.get(
        tables:,
        id: UnitProperty2Id(property_id),
      ))
    })
  case named {
    True -> Nil
    False -> panic as "a crafted item's property has no UnitProperty2 row"
  }
  SentWords(
    ..none,
    random_stats: circuit.property_word(
      property_ids: crafted.property_ids,
      split: crafted.split,
    ),
    core_item2_id: crafted.core_item2_id.value,
    multipliers: circuit.multipliers(tables:, crafted:)
      |> list.map(float32.to_bits),
    crafter_character_id: crafted.crafter_character_id,
  )
}

/// The power level of the item `item`, or of its power core when it was crafted.
pub fn power_level(
  tables tables: table_store.Tables,
  item item: Item2,
  crafted crafted: Option(store.Crafted),
) -> Int {
  case item_property.level_row(tables:, item:, crafted:) {
    Ok(source) -> source.power_level
    // The load cannot check the core's id either: saved data again.
    Error(id) ->
      panic as item_property.describe(error: item_property.NoRow(
          table: "Item2",
          id:,
        ))
  }
}

/// The ItemQuality row of an armor or weapon, which the load requires (`requirements`).
pub fn quality_row(
  tables tables: table_store.Tables,
  id id: ItemQualityId,
) -> ItemQuality {
  case item_quality.get(tables:, id:) {
    Ok(quality) -> quality
    Error(Nil) ->
      panic as "the load requires the ItemQuality row of each armor and weapon"
  }
}

/// The rune slots an armor or weapon of the power level `power_level` has before any is added,
/// and the most it may have (0x14040efb0): none below the level of GameFormula 1024.
pub fn slot_range(
  tables tables: table_store.Tables,
  item item: Item2,
  level power_level: Int,
) -> #(Int, Int) {
  let lowest = case
    game_formula.get(tables:, id: GameFormulaId(rune_level_formula))
  {
    Ok(lowest) -> lowest
    Error(Nil) ->
      panic as "the load requires the GameFormula row of the rune level"
  }
  use <- bool.guard(when: power_level < lowest.dataint01, return: #(0, 0))
  let quality = quality_row(tables:, id: item2.item_quality_id(item))
  let #(has, can_have) = case
    item_rune_instance.get(tables:, id: item2.item_rune_instance_id(item))
  {
    Ok(row) -> #(row.defined_socket_count, case row.socket_count_max {
      0 -> quality.max_runes
      most -> most
    })
    Error(Nil) -> #(quality.default_runes, quality.max_runes)
  }
  let most = int.min(can_have, most_slots)
  #(int.min(has, most), most)
}

fn rune_slots(
  tables tables: table_store.Tables,
  item item: Item2,
  level power_level: Int,
  item_guid item_guid: Int,
) -> Int {
  let #(has, _) = slot_range(tables:, item:, level: power_level)
  let defined = case
    item_rune_instance.get(tables:, id: item2.item_rune_instance_id(item))
  {
    Ok(row) -> [
      row.defined_socket_type00,
      row.defined_socket_type01,
      row.defined_socket_type02,
      row.defined_socket_type03,
      row.defined_socket_type04,
      row.defined_socket_type05,
      row.defined_socket_type06,
      row.defined_socket_type07,
    ]
    Error(Nil) -> []
  }
  int.range(from: 0, to: has, with: 0, run: fn(word, slot) {
    let kind = case list.drop(defined, slot) {
      [defined_type, ..]
        if defined_type >= first_defined_type
        && defined_type <= last_defined_type
      -> defined_type - defined_type_offset
      // This project's guess, after bezgelor's rule: the client rolls an element at random
      // and the server holds none, so one is derived from the item and the slot, which keeps
      // it for as long as the item keeps its id. The client rolls each slot by itself, so
      // the number must be a mixing hash: a CRC-32 ties the slots of an item together.
      _ -> {
        let seed = <<item_guid:64, item2.id(item).value:32, slot:8>>
        digest.number(seed) % list.length(elements) + 1
      }
    }
    int.bitwise_or(word, int.bitwise_shift_left(kind, slot_at(slot)))
  })
}

/// The bit the count of the added slots starts at, three bits (0x14040bcd0).
const added_at = 3

/// The most the count of the added slots holds: the mask of its three bits (0x14040bcd0).
pub const most_added = 7

/// The slots added to the item whose rune slot word is `word`.
pub fn added(word word: Int) -> Int {
  int.bitwise_and(int.bitwise_shift_right(word, added_at), most_added)
}

/// `word` with a slot of the type `kind` added after its slots: the type, and the count of
/// the added slots one higher.
pub fn with_slot(word word: Int, kind kind: Int) -> Int {
  let slot = list.length(rune_types(word:))
  retyped(word:, slot:, kind:) + int.bitwise_shift_left(1, added_at)
}

/// `word` with the slot `slot` of the type `kind`.
pub fn retyped(word word: Int, slot slot: Int, kind kind: Int) -> Int {
  let others =
    int.bitwise_and(
      word,
      int.bitwise_not(int.bitwise_shift_left(7, slot_at(slot))),
    )
  int.bitwise_or(others, int.bitwise_shift_left(kind, slot_at(slot)))
}

/// Where the type of slot `slot` is in the rune slot word.
fn slot_at(slot: Int) -> Int {
  7 + 3 * slot
}

/// The type of each rune slot of the word, in slot order.
pub fn rune_types(word word: Int) -> List(Int) {
  int.range(from: most_slots - 1, to: -1, with: [], run: fn(types, slot) {
    case int.bitwise_and(int.bitwise_shift_right(word, slot_at(slot)), 7) {
      0 -> types
      kind -> [kind, ..types]
    }
  })
}
