//// A request to put runes into the slots of an item (0x085B): what it changes, or the
//// result code it is refused with.
////
//// ```
//// 0x085B ─▶ plan ─▶ Install ─▶ store.ChangeItemRunes ─▶ saved ─▶ installed
////              └─▶ Refusal ─▶ 0x085D
//// ```
////
//// The client's sender sends a list of the item's slots that may be shorter than them
//// (`0x14059d250`). A request is taken whole or refused whole, and the codes are
//// `CodeEnumTradeskillResult`.
////
//// - The item is armor or a weapon with slots, worn or in the bags. Any other is
////   InvalidItem; refusing one in the bank is this project's guess.
//// - A list longer than the slots is InvalidSlot. A slot past the end of the list is read
////   as 0, no rune asked for it, and judged as a 0 in the list is.
//// - An entry equal to the rune its slot holds changes nothing. Any other entry for a
////   filled slot, 0 included, is RuneExists, and so is a list with no new rune (both
////   guesses but for a changed rune, which the client refuses too).
//// - New runes are judged in slot order against the item as the earlier ones leave it:
////   an id that is no rune is InvalidItem; a rune the player may not wear or that does
////   not fit its slot is InvalidSlot (`0x14056afb0`, `genesis_prime/shared/item/rune_fit`);
////   a second rune of a set is DuplicateRune; a second rune with a spell is RuneExists
////   (the code is a guess); and a unique rune for a worn item that a worn item already
////   holds is DuplicateRune (`0x14059ccb0`).
//// - The runes come from the bags, the lowest bag index first; a stack offered in the
////   open trade is not taken from. Bags short of any is MissingRune.
//// - The item becomes soulbound, as the client's window warns (`0x14059d250`).

import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/inventory
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/code_enum_tradeskill_result.{
  type CodeEnumTradeskillResult, DuplicateRune, InvalidItem, InvalidSlot,
  MissingRune, RuneExists, Success,
}
import genesis_prime/data/message/item_runes_changed.{ItemRunesChanged}
import genesis_prime/data/message/rune_result.{RuneResult}
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/rune_fit
import genesis_prime/shared/item/sent_words
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set.{type Set}

/// What an accepted request changes: the item as it is held before, its slot word and
/// runes after, and what the runes take from the bags.
pub type Install {
  Install(item: HeldItem, runes: store.ItemRunes, taken: List(store.SoldStack))
}

/// Why a request is refused.
pub type Refusal {
  /// The result code the client is told.
  Refused(code: CodeEnumTradeskillResult)
  /// The equip check of the item or of a rune cannot read the tables.
  Broken(item2_id: Item2Id, error: equip_requirement.CheckError)
}

/// What the request to make the slots of the item `guid` hold `ids` changes for the
/// character that holds `items`.
pub fn plan(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  offered offered: Set(Int),
  wearer wearer: Wearer,
  guid guid: Int,
  ids ids: List(Int),
) -> Result(Install, Refusal) {
  use #(host, row) <- result.try(host(tables:, items:, guid:))
  let word =
    sent_words.of(
      tables:,
      item2_id: host.item2_id,
      item_guid: host.item_guid,
      words: host.words,
    ).rune_slots
  let types = sent_words.rune_types(word:)
  let slots = list.length(types)
  use <- bool.guard(when: slots == 0, return: Error(Refused(InvalidItem)))
  use <- bool.guard(
    when: list.length(ids) > slots,
    return: Error(Refused(InvalidSlot)),
  )
  let asked = list.append(ids, list.repeat(0, slots - list.length(ids)))
  let held = case host.words.runes {
    Some(runes) -> runes.rune_item_ids
    option.None -> list.repeat(0, slots)
  }
  use new <- result.try(new_runes(held:, asked:, types:))
  use judged <- result.try(
    list.try_fold(new, held, fn(filled, rune) {
      let #(slot, slot_type, rune_id) = rune
      use _ <- result.map(judge(
        tables:,
        items:,
        wearer:,
        host:,
        row:,
        filled:,
        slot_type:,
        rune_id:,
      ))
      list.index_map(filled, fn(kept, index) {
        case index == slot {
          True -> rune_id
          False -> kept
        }
      })
    }),
  )
  use taken <- result.map(drawn(
    items:,
    offered:,
    wanted: list.map(new, fn(rune) { rune.2 }),
  ))
  Install(
    item: host,
    runes: store.ItemRunes(slot_word: word, rune_item_ids: judged),
    taken:,
  )
}

/// The item the request names, with its row.
fn host(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  guid guid: Int,
) -> Result(#(HeldItem, Item2), Refusal) {
  let worn_or_bagged = [bank_place.worn_location, bank_place.inventory_location]
  let found =
    list.find(items, fn(item) {
      item.item_guid == guid && list.contains(worn_or_bagged, item.location)
    })
    |> result.try(fn(item) {
      item2.get(tables:, id: item.item2_id)
      |> result.map(fn(row) { #(item, row) })
    })
  case found {
    Ok(#(item, row)) ->
      case item_property.is_armor_or_weapon(family: row.item2_family_id) {
        True -> Ok(#(item, row))
        False -> Error(Refused(InvalidItem))
      }
    Error(Nil) -> Error(Refused(InvalidItem))
  }
}

/// The slot, its type and the rune of each entry that fills an empty slot.
fn new_runes(
  held held: List(Int),
  asked asked: List(Int),
  types types: List(Int),
) -> Result(List(#(Int, Int, Int)), Refusal) {
  let entries = list.zip(types, list.zip(held, asked))
  use new <- result.try(
    list.index_fold(entries, Ok([]), fn(so_far, entry, slot) {
      use new <- result.try(so_far)
      case entry {
        #(_, #(holds, asks)) if holds == asks -> Ok(new)
        #(slot_type, #(0, rune_id)) -> Ok([#(slot, slot_type, rune_id), ..new])
        _ -> Error(Refused(RuneExists))
      }
    }),
  )
  case new {
    [] -> Error(Refused(RuneExists))
    _ -> Ok(list.reverse(new))
  }
}

/// Whether the rune `rune_id` may fill an empty slot of the type `slot_type` of the item,
/// whose slots hold `filled`.
fn judge(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  wearer wearer: Wearer,
  host host: HeldItem,
  row row: Item2,
  filled filled: List(Int),
  slot_type slot_type: Int,
  rune_id rune_id: Int,
) -> Result(Nil, Refusal) {
  use rune <- result.try(case item2.get(tables:, id: Item2Id(rune_id)) {
    Ok(rune) ->
      case rune_fit.is_rune(rune) {
        True -> Ok(rune)
        False -> Error(Refused(InvalidItem))
      }
    Error(Nil) -> Error(Refused(InvalidItem))
  })
  use _ <- result.try(wearable(
    tables:,
    wearer:,
    item2_id: Item2Id(rune_id),
    crafted: option.None,
  ))
  use _ <- result.try(wearable(
    tables:,
    wearer:,
    item2_id: host.item2_id,
    crafted: host.words.crafted,
  ))
  use fits <- result.try(
    rune_fit.fits(
      tables:,
      rune:,
      host: row,
      crafted: host.words.crafted,
      slot_type:,
    )
    |> result.map_error(broken(item2_id: Item2Id(rune_id), error: _)),
  )
  use <- bool.guard(when: !fits, return: Error(Refused(InvalidSlot)))
  use <- bool.guard(
    when: rune_fit.of_set(tables:, rune:) && list.contains(filled, rune_id),
    return: Error(Refused(DuplicateRune)),
  )
  use <- bool.guard(
    when: rune_fit.has_spell(tables:, rune:)
      && list.any(filled, fn(id) {
      case item2.get(tables:, id: Item2Id(id)) {
        Ok(other) -> rune_fit.has_spell(tables:, rune: other)
        Error(Nil) -> False
      }
    }),
    return: Error(Refused(RuneExists)),
  )
  use held_by_worn <- result.try(worn_holds(
    tables:,
    items:,
    host:,
    filled:,
    rune:,
  ))
  case held_by_worn {
    True -> Error(Refused(DuplicateRune))
    False -> Ok(Nil)
  }
}

fn broken(
  item2_id item2_id: Item2Id,
  error error: item_property.ItemPropertyError,
) -> Refusal {
  Broken(item2_id:, error: equip_requirement.NoItemProperties(error:))
}

/// The client's equip check of one row (`0x14056afb0`).
fn wearable(
  tables tables: table_store.Tables,
  wearer wearer: Wearer,
  item2_id item2_id: Item2Id,
  crafted crafted: option.Option(store.Crafted),
) -> Result(Nil, Refusal) {
  case equip_requirement.check(tables:, item2_id:, crafted:, wearer:) {
    Ok(equip_requirement.Wearable) -> Ok(Nil)
    Ok(equip_requirement.Refused(..))
    | Ok(equip_requirement.PrerequisiteNotRead(..)) ->
      Error(Refused(InvalidSlot))
    Error(error) -> Error(Broken(item2_id:, error:))
  }
}

/// Whether the rune is unique, the item worn and a worn item, the item itself as `filled`
/// leaves it among them, holds the rune (`0x14059ccb0`).
fn worn_holds(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  host host: HeldItem,
  filled filled: List(Int),
  rune rune: Item2,
) -> Result(Bool, Refusal) {
  let item2_id = Item2Id(rune.id)
  use unique <- result.try(
    item_property.is_unique_equipped(tables:, item2_id: rune.id)
    |> result.map_error(broken(item2_id:, error: _)),
  )
  use <- bool.guard(
    when: !unique || host.location != bank_place.worn_location,
    return: Ok(False),
  )
  use <- bool.guard(when: list.contains(filled, rune.id), return: Ok(True))
  inventory.worn_runes(tables:, items:, but: [host.item_guid])
  |> result.map(list.contains(_, rune.id))
  |> result.map_error(broken(item2_id:, error: _))
}

/// What the runes `wanted` take from the bags' stacks that are not offered in a trade.
fn drawn(
  items items: List(HeldItem),
  offered offered: Set(Int),
  wanted wanted: List(Int),
) -> Result(List(store.SoldStack), Refusal) {
  list.unique(wanted)
  |> list.try_map(fn(rune_id) {
    let stacks =
      list.filter(items, fn(item) {
        item.location == bank_place.inventory_location
        && item.item2_id == Item2Id(rune_id)
        && !set.contains(offered, item.item_guid)
      })
    let count = list.count(wanted, fn(id) { id == rune_id })
    case inventory.drawn(held: stacks, wanted: count) {
      #(taken, 0) -> Ok(taken)
      _ -> Error(Refused(MissingRune))
    }
  })
  |> result.map(list.flatten)
}

/// The items and the frames of a saved install: each stack lowered or gone, the item's
/// flags, its runes and the result, in that order.
pub fn installed(
  items items: List(HeldItem),
  install install: Install,
) -> #(List(HeldItem), List(Frame)) {
  let Install(item: host, runes:, taken:) = install
  let item_flags =
    int.bitwise_or(host.words.item_flags, item_property.soulbound_bit)
  let filled =
    inventory.lowered(items:, taken:)
    |> list.map(fn(item) {
      case item.item_guid == host.item_guid {
        True ->
          HeldItem(
            ..item,
            words: ItemWords(..item.words, item_flags:, runes: Some(runes)),
          )
        False -> item
      }
    })
  let frames =
    list.map(taken, inventory.lowered_frame(_, reason: item_frame.crafting))
    |> list.append([
      inventory.item_flags_changed_frame(guid: host.item_guid, item_flags:),
      runes_frame(guid: host.item_guid, runes:),
      result_frame(result: Success),
    ])
  #(filled, frames)
}

fn runes_frame(guid guid: Int, runes runes: store.ItemRunes) -> Frame {
  let body =
    bit_stream.must(
      ItemRunesChanged(
        item_guid: guid,
        rune_slots: runes.slot_word,
        rune_item_ids: runes.rune_item_ids,
      ),
      item_runes_changed.encode,
    )
  Frame(message_id: item_runes_changed.message_id, body:)
}

/// The 0x085D with the result code.
pub fn result_frame(result result: CodeEnumTradeskillResult) -> Frame {
  Frame(
    message_id: rune_result.message_id,
    body: bit_stream.must(RuneResult(result:), rune_result.encode),
  )
}
