//// The two words an item a character holds is sent with: the random-stat word and the rune
//// slot word. Only armor and weapons have rune slots (0x14040efb0), and the client builds no
//// rune data for one whose random-stat word is of version 0 (0x14040bd50,
//// `opcode.0x111.rune_words`), so those two families are always sent version 1. Version 1
//// with no choice still counts as no random stats (0x14040e6d0).
////
//// ```
//// random-stat word, u64    the stored word; armor or a weapon with none stored is sent
////                          version 1 with no choice
////
//// rune slot word, u32
////   bits 0..5     slots added to the item, 0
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
import genesis_prime/data/table/id.{type Item2Id, GameFormulaId}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item_quality
import genesis_prime/data/table/item_rune_instance
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/digest
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/random_stat_word
import gleam/bool
import gleam/int
import gleam/list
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

/// The types a slot the row leaves open may get: the elements, never fusion (0x14040eed0).
const elements = 6

/// The two words, the power core, the multipliers as 32-bit float bits and the maker, as an
/// item message carries them: 0, no multiplier and 0 for an item no one crafted.
pub type SentWords {
  SentWords(
    random_stats: Int,
    rune_slots: Int,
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
    core_item2_id: 0,
    multipliers: [],
    crafter_character_id: 0,
  )

/// The five multipliers of a message that always carries five: those of `sent`, or 1.0.
pub fn five_multipliers(sent sent: SentWords) -> List(Int) {
  let whole = float32.to_bits(1.0)
  list.append(sent.multipliers, list.repeat(whole, 5)) |> list.take(5)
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
  let random_stats = words.random_stats
  let item = case item2.get(tables:, id: item2_id) {
    Ok(item) -> item
    // The load cannot check this: the id comes from the character's saved items. One without
    // a row is broken saved data, and it stops the player's process.
    Error(Nil) -> panic as "a held item's Item2 row is missing"
  }
  use <- bool.guard(
    when: !item_property.is_armor_or_weapon(family: item.item2_family_id),
    return: SentWords(..none, random_stats:),
  )
  SentWords(
    ..none,
    random_stats: random_stat_word.versioned(word: random_stats),
    rune_slots: rune_slots(tables:, item:, item_guid:),
  )
}

fn rune_slots(
  tables tables: table_store.Tables,
  item item: Item2,
  item_guid item_guid: Int,
) -> Int {
  let level = case
    game_formula.get(tables:, id: GameFormulaId(rune_level_formula))
  {
    Ok(level) -> level
    Error(Nil) ->
      panic as "the load requires the GameFormula row of the rune level"
  }
  use <- bool.guard(when: item.power_level < level.dataint01, return: 0)
  let quality = case
    item_quality.get(tables:, id: item2.item_quality_id(item))
  {
    Ok(quality) -> quality
    Error(Nil) ->
      panic as "the load requires the ItemQuality row of each armor and weapon"
  }
  let #(has, can_have, defined) = case
    item_rune_instance.get(tables:, id: item2.item_rune_instance_id(item))
  {
    Ok(row) -> #(
      row.defined_socket_count,
      case row.socket_count_max {
        0 -> quality.max_runes
        most -> most
      },
      [
        row.defined_socket_type00,
        row.defined_socket_type01,
        row.defined_socket_type02,
        row.defined_socket_type03,
        row.defined_socket_type04,
        row.defined_socket_type05,
        row.defined_socket_type06,
        row.defined_socket_type07,
      ],
    )
    Error(Nil) -> #(quality.default_runes, quality.max_runes, [])
  }
  int.range(
    from: 0,
    to: has |> int.min(can_have) |> int.min(most_slots),
    with: 0,
    run: fn(word, slot) {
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
          digest.number(seed) % elements + 1
        }
      }
      int.bitwise_or(word, int.bitwise_shift_left(kind, 7 + 3 * slot))
    },
  )
}
