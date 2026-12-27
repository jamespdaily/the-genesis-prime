//// The rule of the client's salvage request for an item (0x015E): which request the server
//// answers and what the item gives. A loot bag gives one of its recorded contents, gear one
//// of the results `salvage_yield` lists for it, and a quest item all that `salvage_yield` names
//// for it, so all go the same way from there.
////
//// ```
//// 0x015E (place, guid) ─▶ decide ─▶ NotSent    a request the client's sender never makes
////                                ├ Refused    the client's CanSalvageItem would refuse: 0x56A with its code
////                                ├ NoEffect   worn or banked gear, or an item with nothing to give
////                                ├ Gives      a quest item: it gives one of each of its yield
////                                └ Opens      a bag with a record, or gear: it gives one of a list
//// ```
////
//// - The client's sender `0x1403c1460` refuses without sending a location of 300 or more, a bag
////   index of 0xffffffff and a worn index of 31 or more, and looks the item up at the place with
////   `0x1403ac780`; the guid it sends is that item's. A held flags byte with bit 4 (0x10) shows
////   item error 0x48 (`opcode.0x567`).
//// - `CanSalvageItem` (`0x1403d67d0`) refuses, in this order: Item2 flags 0x100 with 0x48; no
////   Salvage row for the Item2 type at or below the item's power level and no SalvageException row
////   with 0x48; a level below
////   GameFormula 1034's dataint0 with no exception row holding bit 0 with 0x2a; then the exception
////   row's bit 1 (2) with 0x2a while the level is below the Item2's requiredLevel (1 for 0), and
////   its bit 2 (4) with 0x20 unless the player holds Item2 74335 or 74313.
//// - The level the Salvage rows are held to is the item's power level: the client's FindSalvageRows
////   takes it as its fourth argument from the item's properties at +4 (`SalvageItem` `0x1403c1460`
////   passes the held item's properties, or the record's at +8), which
////   `SetItemPowerLevelAndBudgetScale` (`0x14040d060`) sets from Item2.powerLevel. The client
////   replaces it only for an Item2 with flags bit 20 and a level the held item carries, which the
////   server does not keep, so an item with such a level is held to its Item2.powerLevel here (a gap).
////   A crafted item's is its power core's (`0x14040d5d0`). Its own row's gives this check the same answer: each
////   type with a crafting socket has a Salvage row of level 5, and no item with a socket and no
////   core is below level 8.
//// - Bit 0 (1) of the exception row is what the client takes as a right-click salvage
////   (`CanAutoSalvageItem`, `0x1403ad020`), so a bag opens by its request. An item that only a
////   Salvage row allows is sent by the confirm button, from level 8 up.
//// - Marked guesses: the client's tables hold no contents of a bag, so a bag with a retail record
////   (genesis_prime/shared/item/loot_bag_content) gives one of its items and a bag with none is
////   refused with 0x48 and kept; the keys are not modelled, so a key item is refused with 0x20.
//// - **Gear** is an item that only a Salvage row allows, sent by the confirm button. Gear that is
////   worn or in the bank is not salvaged: the client's sender would send a worn item, but the
////   stock Salvage windows list the bags only (a marked guess). A loot bag opens from the bank.

import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/salvage
import genesis_prime/data/table/salvage_exception
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/creature/creature_drop.{type Drop}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/loot_bag_content.{type BagContents}
import genesis_prime/shared/item/salvage_yield
import genesis_prime/shared/spell/spell_effect
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// What the rule makes of a request.
pub type Decision {
  /// The request is one the client's own sender never sends.
  NotSent
  /// The request changes nothing.
  NoEffect(why: String)
  /// The request is refused with the item error `code`, the item kept.
  Refused(item: HeldItem, code: Int)
  /// The item is a bag with a record or gear: it gives one of `drops`.
  Opens(bag: HeldItem, drops: List(Drop))
  /// The item is a quest item: it gives one of each Item2 of `yields`, with no draw.
  Gives(bag: HeldItem, yields: List(Int))
}

/// What the Salvage and SalvageException tables say of an item: the flags of each exception row by
/// Item2, the lowest level of the Salvage rows of each Item2 type, and the level a salvage needs
/// without an exception row (GameFormula 1034's dataint0).
pub type Index {
  Index(
    exceptions: Dict(Int, Int),
    salvage_levels: Dict(Int, Int),
    salvage_level: Int,
  )
}

/// The GameFormula row that holds the level a salvage needs.
const level_formula = 1034

/// The item error 0x48 of the client's refusal of an item that cannot be salvaged.
pub const error_unusable = 0x48

/// The item error 0x2a of a level below the one a salvage needs.
pub const error_level = 0x2a

/// The item error 0x20 of a salvage that needs a key the player lacks.
pub const error_key = 0x20

const flag_auto_salvage = 1

const flag_level_gate = 2

const flag_needs_key = 4

/// Item2 flags bit 8 (0x100): the item cannot be salvaged.
const item_flag_no_salvage = 0x100

/// The held flags byte's bit 4 (0x10).
const held_flag_skips_salvage = 0x10

const index_key: table_store.DerivedKey(Index) =
  table_store.DerivedKey("LootBagIndex")

/// The SalvageException flags of each Item2 and the Item2 types that have a Salvage row, built
/// once at the tables' load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: index_key, build: fn(tables) {
    use formula <- result.map(
      game_formula.get(tables:, id: GameFormulaId(level_formula))
      |> result.replace_error(
        "the GameFormula row "
        <> int.to_string(level_formula)
        <> " that holds the level a salvage needs is missing",
      ),
    )
    Index(
      exceptions: salvage_exception.all(tables)
        |> list.map(fn(row) { #(row.item2_id, row.flags) })
        |> dict.from_list,
      salvage_levels: lowest_levels(salvage.all(tables)),
      salvage_level: formula.dataint0,
    )
  })
}

/// The lowest level of the Salvage rows of each Item2 type.
pub fn lowest_levels(rows: List(salvage.Salvage)) -> Dict(Int, Int) {
  list.fold(rows, dict.new(), fn(levels, row) {
    dict.upsert(levels, row.item2_type_id, fn(lowest) {
      case lowest {
        Some(level) -> int.min(level, row.level)
        None -> row.level
      }
    })
  })
}

/// Whether a Salvage row of the item's type is at or below its power level (the client's
/// FindSalvageRows), or no Salvage row names the type.
pub fn salvage_row_reaches(
  levels levels: Dict(Int, Int),
  row row: item2.Item2,
) -> Result(Bool, Nil) {
  dict.get(levels, row.item2_type_id)
  |> result.map(fn(lowest) { lowest <= row.power_level })
}

/// What the request for the item at `place` with `item_guid` is, of a player of `level`.
pub fn decide(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  contents contents: BagContents,
  level level: Int,
  place place: ItemPlace,
  item_guid item_guid: Int,
) -> Decision {
  case sent(items:, place:, item_guid:) {
    Error(Nil) -> NotSent
    Ok(item) -> {
      let index = table_store.derived(tables:, key: index_key)
      case refusal(tables:, index:, level:, item:) {
        Ok(code) -> Refused(item:, code:)
        Error(Nil) -> allowed(tables:, index:, contents:, item:)
      }
    }
  }
}

/// The item the client's sender finds at the place and names by its guid, when its bounds and
/// its lookup let the request be sent.
fn sent(
  items items: List(HeldItem),
  place place: ItemPlace,
  item_guid item_guid: Int,
) -> Result(HeldItem, Nil) {
  let in_bounds =
    place.location < 300
    && place.bag_index != 0xFFFFFFFF
    && { place.location != 0 || place.bag_index < 0x1F }
  case in_bounds {
    False -> Error(Nil)
    True ->
      item_lookup.held_at(items:, place:)
      |> result.try(fn(item) {
        case item.item_guid == item_guid {
          True -> Ok(item)
          False -> Error(Nil)
        }
      })
  }
}

/// The item error the client's checks give the item, in their order, or none.
fn refusal(
  tables tables: table_store.Tables,
  index index: Index,
  level level: Int,
  item item: HeldItem,
) -> Result(Int, Nil) {
  let item2 = item2.get(tables:, id: item.item2_id)
  let item_flags = case item2 {
    Ok(row) -> row.flags
    Error(Nil) -> 0
  }
  let exception = dict.get(index.exceptions, item.item2_id.value)
  let has_salvage_row = case item2 {
    Ok(row) ->
      salvage_row_reaches(levels: index.salvage_levels, row:) == Ok(True)
    Error(Nil) -> False
  }
  let flags = result.unwrap(exception, 0)
  let required = case item2 {
    Ok(row) -> item_property.required_level_of(row)
    Error(Nil) -> 1
  }
  list.find_map(
    [
      #(
        spell_effect.has_flag(item.words.item_flags, held_flag_skips_salvage),
        error_unusable,
      ),
      #(spell_effect.has_flag(item_flags, item_flag_no_salvage), error_unusable),
      #(!has_salvage_row && exception == Error(Nil), error_unusable),
      #(
        level < index.salvage_level
          && !spell_effect.has_flag(flags, flag_auto_salvage),
        error_level,
      ),
      #(
        spell_effect.has_flag(flags, flag_level_gate) && level < required,
        error_level,
      ),
      #(spell_effect.has_flag(flags, flag_needs_key), error_key),
    ],
    fn(check) {
      case check.0 {
        True -> Ok(check.1)
        False -> Error(Nil)
      }
    },
  )
}

/// What an item the client would send does: a quest item gives its yield, a bag with a record
/// opens, gear is salvaged, and any other has nothing to give. A quest item's exception row
/// lacks the right-click bit, so it is looked up first.
fn allowed(
  tables tables: table_store.Tables,
  index index: Index,
  contents contents: BagContents,
  item item: HeldItem,
) -> Decision {
  case salvage_yield.quest_yield(item.item2_id.value) {
    Ok(yields) -> from_bags(item:, decided: fn() { Gives(bag: item, yields:) })
    Error(Nil) -> other(tables:, index:, contents:, item:)
  }
}

/// What an item that is no quest item does.
fn other(
  tables tables: table_store.Tables,
  index index: Index,
  contents contents: BagContents,
  item item: HeldItem,
) -> Decision {
  case dict.get(index.exceptions, item.item2_id.value) {
    Error(Nil) -> salvaged(tables:, item:)
    Ok(flags) ->
      case spell_effect.has_flag(flags, flag_auto_salvage) {
        False ->
          NoEffect(
            why: "the item's SalvageException row does not hold the right-click bit",
          )
        True ->
          case
            loot_bag_content.get(contents:, bag_item2_id: item.item2_id.value)
          {
            Ok(drops) -> Opens(bag: item, drops:)
            Error(Nil) -> Refused(item:, code: error_unusable)
          }
      }
  }
}

/// `decided` for an item in the bags: a worn or banked one is not salvaged.
fn from_bags(
  item item: HeldItem,
  decided decided: fn() -> Decision,
) -> Decision {
  use <- bool.guard(
    when: item.location != bank_place.inventory_location,
    return: NoEffect(why: "worn and banked gear is not salvaged"),
  )
  decided()
}

/// What gear gives: one of its salvage results, by its power level (a crafted item's is its
/// power core's), from the bags only.
fn salvaged(
  tables tables: table_store.Tables,
  item item: HeldItem,
) -> Decision {
  use <- from_bags(item:)
  let found = {
    use row <- result.try(item2.get(tables:, id: item.item2_id))
    use leveled <- result.try(
      item_property.level_row(tables:, item: row, crafted: item.words.crafted)
      |> result.replace_error(Nil),
    )
    salvage_yield.drops(tables:, row:, level: leveled.power_level)
  }
  case found {
    Ok(drops) -> Opens(bag: item, drops:)
    Error(Nil) ->
      NoEffect(
        why: "the item's type has no salvage results, or its row or its power core's is missing",
      )
  }
}
