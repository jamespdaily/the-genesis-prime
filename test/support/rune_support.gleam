//// The held items, scenes and frames of the rune tests.
////
//// - Hosts: Item2 84804 (a shoulder piece of item level 5, one Life slot), 11642 (legs of item
////   level 10, two slots), 69754 (a chest of item level 100, required level 50, five slots, the
////   first Fusion), 90178 and 90179 (a chest and legs of item level 135, two slots) and 84303 (a
////   PvP chest of item level 70).
//// - Plain Fire runes: 78240 (item level 10, no required item level) and 78320 (required item
////   level 70). A word's slot types are 1 Air, 2 Water, 3 Earth, 4 Fire, 5 Logic, 6 Life and
////   7 Fusion, three bits each from bit 7 (`opcode.0x56d`, `0x14040f320`).

import character/world_entry_support
import genesis_prime/character/character.{State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/code_enum_tradeskill_result.{
  type CodeEnumTradeskillResult,
}
import genesis_prime/data/message/item_runes_changed.{ItemRunesChanged}
import genesis_prime/data/message/rune_result.{RuneResult}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import genesis_prime/shared/item/durability
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/facts_support
import support/fixture_tables
import support/mail_support
import support/path_unlock_support
import support/vendor_support

pub const air = 1

pub const water = 2

pub const earth = 3

pub const fire = 4

pub const logic = 5

pub const life = 6

pub const fusion = 7

/// The five slot types the tests store on the chest 69754, whose row types only the first.
pub const chest_types = [fusion, fire, fire, fire, fire]

/// The rune slot word of these slot types, in slot order.
pub fn word(types types: List(Int)) -> Int {
  list.index_fold(types, 0, fn(word, kind, slot) {
    int.bitwise_or(word, int.bitwise_shift_left(kind, 7 + 3 * slot))
  })
}

/// One item of Item2 `item2_id` in the bag slot `index`.
pub fn in_bag(
  guid guid: Int,
  item2_id item2_id: Int,
  index index: Int,
) -> HeldItem {
  vendor_support.in_bag(
    guid:,
    item2_id: fixture_tables.root("Item2", item2_id),
    index:,
    count: 1,
  )
}

/// A character of this class and level entered holding `items`, under `tables`.
pub fn entered_on(
  tables tables: table_store.Tables,
  class class: Int,
  level level: Int,
  items items: List(HeldItem),
) -> #(character.State, Rules) {
  let held = world_entry_support.character(class:, faction: 167, level:)
  let #(_, played, _) =
    world_entry_support.entry_holding_played(tables:, character: held, items:)
  let rules = world_entry_support.character_rules(character: played, tables:)
  #(State(..played, items:), rules)
}

/// The client's `intent` as the connection forwards it.
pub fn sends(intent: intent_character.Intent) -> character_message.Message {
  character_message.Forwarded(seq: 1, intent:, facts: facts_support.none())
}

/// `item` with all its durability lost.
pub fn broken(
  tables tables: table_store.Tables,
  item item: HeldItem,
) -> HeldItem {
  HeldItem(
    ..item,
    words: ItemWords(
      ..item.words,
      durability_lost: durability.most_of(tables:, item:),
    ),
  )
}

/// One item of Item2 `item2_id` worn at the bag index `index`.
pub fn worn(
  guid guid: Int,
  item2_id item2_id: Int,
  index index: Int,
) -> HeldItem {
  HeldItem(..in_bag(guid:, item2_id:, index:), location: 0)
}

/// `item` with its runes stored: slots of the types `types`, holding `ids`.
pub fn holding(
  item item: HeldItem,
  types types: List(Int),
  ids ids: List(Int),
) -> HeldItem {
  HeldItem(
    ..item,
    words: ItemWords(
      ..item.words,
      runes: Some(store.ItemRunes(slot_word: word(types:), rune_item_ids: ids)),
    ),
  )
}

/// The 0x56D that gives the item's slot word and runes.
pub fn runes_frame(
  guid guid: Int,
  word word: Int,
  ids ids: List(Int),
) -> Frame {
  Frame(
    message_id: item_runes_changed.message_id,
    body: bit_stream.must(
      ItemRunesChanged(item_guid: guid, rune_slots: word, rune_item_ids: ids),
      item_runes_changed.encode,
    ),
  )
}

/// The 0x85D with the result code.
pub fn result_frame(result result: CodeEnumTradeskillResult) -> Frame {
  Frame(
    message_id: rune_result.message_id,
    body: bit_stream.must(RuneResult(result:), rune_result.encode),
  )
}

/// The request the outs ask the store, `Error` when they ask none.
pub fn asked(outs outs: List(Out)) -> Result(store.Request, Nil) {
  list.first(path_unlock_support.asked(outs:))
}

/// The frames with one of these message ids among those the outs write.
pub fn written_of(outs outs: List(Out), ids ids: List(Int)) -> List(Frame) {
  mail_support.written(outs:)
  |> list.filter(fn(frame) { list.contains(ids, frame.message_id) })
}
