//// The two words an item a character holds is sent with
//// (`genesis_prime/shared/item/sent_words`). Expected values come from these places.
//// - `0x14040bd50` and `0x14040e6d0`: the client unpacks an armor's or weapon's word of
////   version 0 to no word, and reads version 1 with no other bit set as no data.
//// - `0x14040efb0`: only families 1 (armor) and 2 (weapon) have rune slots; none below the
////   power level `GameFormula` 1024 `dataint01` (5); the count is the smaller of the slots
////   the item has and the slots it can have: `ItemRuneInstance.definedSocketCount` when the
////   item's row exists, else `ItemQuality.defaultRunes`, and `ItemRuneInstance.socketCountMax`
////   when the row exists and it is not 0, else `ItemQuality.maxRunes`; at most 8.
//// - `opcode.0x111.rune_words`: slot i's type, 1 to 7, is at bits 7+3i to 9+3i.
//// - `0x14040eed0`: a `definedSocketType` of 7 to 13 types the slot 1 to 7 (7 is fusion);
////   any other slot gets one of the elements 1 to 6.
//// - That an item's elements are the same every time it is sent, and differ between items, is
////   the project owner's decision; bezgelor's `default_slots` chooses elements (a lead).
//// - The rows are `Item2`, `ItemQuality` and `ItemRuneInstance` of the client's tables.

import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  GameFormulaId, Item2FamilyId, Item2Id, ItemQualityId, ItemRuneInstanceId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_quality
import genesis_prime/data/table/item_rune_instance
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/sent_words
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/string
import support/character_tables
import support/client_tables
import tools/owned_test
import unitest

/// Version 1 with no choice (`0x14040bd50`).
const no_choice = 0x0100000000000000

/// The words of the item `guid` of the Item2 `item2_id` whose stored word is 0.
fn unrolled(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  guid guid: Int,
) -> sent_words.SentWords {
  sent_words.of(
    tables:,
    item2_id: Item2Id(item2_id),
    item_guid: guid,
    random_stats: 0,
  )
}

/// The types of the eight slots of a rune slot word (`opcode.0x111.rune_words`), 0 for none.
fn types(rune_slots: Int) -> List(Int) {
  [0, 1, 2, 3, 4, 5, 6, 7]
  |> list.map(fn(slot) {
    int.bitwise_and(int.bitwise_shift_right(rune_slots, 7 + 3 * slot), 7)
  })
}

/// Whether the word has no bit outside the eight slots' types.
fn only_types(rune_slots: Int) -> Bool {
  int.bitwise_and(rune_slots, 0x7f) == 0
  && int.bitwise_shift_right(rune_slots, 31) == 0
}

/// Whether the first `count` slots are typed and no slot past them is.
fn typed_up_to(rune_slots rune_slots: Int, count count: Int) -> Bool {
  let #(counted, past) = list.split(types(rune_slots), count)
  only_types(rune_slots)
  && list.all(counted, fn(kind) { kind != 0 })
  && list.all(past, fn(kind) { kind == 0 })
}

fn first_type(item2_id item2_id: Int, guid guid: Int) -> Int {
  let words = unrolled(tables: character_tables.shared(), item2_id:, guid:)
  let assert [first, ..] = types(words.rune_slots) as "a word has eight slots"
  first
}

fn guids() -> List(Int) {
  int.range(from: 1, to: 201, with: [], run: fn(guids, guid) { [guid, ..guids] })
}

pub fn an_item_has_as_many_typed_slots_as_the_client_counts_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    #(1375, 0, "power level 3, below GameFormula 1024's 5"),
    #(13_176, 0, "quality 2 has 0 slots by default, whatever its maximum of 1"),
    #(1139, 1, "no rune instance row: quality 3's 1 of at most 2"),
    #(69_754, 5, "rune instance 140's 5; its maximum 0 leaves quality 6's 5"),
    #(74_331, 2, "rune instance 2's 2, of quality 4's maximum 3"),
  ]
  list.each(cases, fn(row) {
    let #(item2_id, count, why) = row
    let words = unrolled(tables: character_tables.shared(), item2_id:, guid: 7)
    assert typed_up_to(rune_slots: words.rune_slots, count:)
      as { "Item2 " <> int.to_string(item2_id) <> ": " <> why }
  })
}

pub fn a_slot_the_items_row_types_keeps_that_type_and_the_rest_are_elements_test() -> Nil {
  use <- owned_test.run(10_000)
  let slots = fn(item2_id) {
    types(
      unrolled(tables: character_tables.shared(), item2_id:, guid: 7).rune_slots,
    )
  }
  let assert [first, b, c, d, e, ..] = slots(69_754) as "eight slots"
  assert first == 7 as "rune instance 140 types slot 0 as 13, which is 7"
  assert list.all([b, c, d, e], fn(kind) { kind >= 1 && kind <= 6 })
    as "the four slots its row leaves untyped hold elements"
  let assert [first, second, ..] = slots(74_331) as "eight slots"
  assert first == 1 as "rune instance 2 types slot 0 as 7, which is 1"
  assert second >= 1 && second <= 6 as "its second slot holds an element"
  let assert [first, ..] = slots(84_804) as "eight slots"
  assert first == 6 as "rune instance 139 types slot 0 as 12, which is 6"
}

pub fn an_undefined_slot_is_one_of_six_elements_and_never_fusion_test() -> Nil {
  use <- owned_test.run(10_000)
  let seen =
    list.map(guids(), fn(guid) { first_type(item2_id: 1139, guid:) })
    |> list.unique
    |> list.sort(int.compare)
  assert seen == [1, 2, 3, 4, 5, 6]
    as "200 items hold every element and nothing else"
}

pub fn the_same_item_has_the_same_elements_every_time_and_other_items_differ_test() -> Nil {
  use <- owned_test.run(10_000)
  let words = fn(item2_id, guid) {
    unrolled(tables: character_tables.shared(), item2_id:, guid:).rune_slots
  }
  assert list.map(guids(), words(69_754, _))
    == list.map(guids(), words(69_754, _))
    as "an item's elements do not change between two sends"
  assert list.length(list.unique(list.map(guids(), words(1139, _)))) > 1
    as "two items of one row differ by their ids"
  assert list.map(guids(), first_type(item2_id: 1139, guid: _))
    != list.map(guids(), fn(guid) {
      let assert [_, second, ..] = types(words(69_754, guid)) as "eight slots"
      second
    })
    as "an item's element is not a matter of its id alone"
}

pub fn only_armor_and_weapons_are_given_version_1_and_rune_slots_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  assert unrolled(tables:, item2_id: 14_838, guid: 7)
    == sent_words.SentWords(random_stats: 0, rune_slots: 0)
    as "Item2 14838 is family 16: its word stays 0 and it has no slot"
  assert unrolled(tables:, item2_id: 1139, guid: 7).random_stats == no_choice
    as "0x14040bd50: armor with no word is sent as version 1 with no choice"
  let rolled = 0x0100000000000001
  assert sent_words.of(
      tables:,
      item2_id: Item2Id(1139),
      item_guid: 7,
      random_stats: rolled,
    ).random_stats
    == rolled
    as "a word the item was made with is sent as it is"
}

/// The slots the client counts for the row (`0x14040efb0`), from the row's and the tables'
/// values.
fn counted(tables tables: table_store.Tables, row row: item2.Item2) -> Int {
  let assert Ok(formula) = game_formula.get(tables:, id: GameFormulaId(1024))
    as "GameFormula 1024 is a row"
  let assert Ok(quality) =
    item_quality.get(
      tables:,
      id: ItemQualityId(item2.item_quality_id(row).value),
    )
    as "an armor or weapon has a quality row"
  let instance =
    item_rune_instance.get(
      tables:,
      id: ItemRuneInstanceId(item2.item_rune_instance_id(row).value),
    )
    |> option.from_result
  let has = case instance {
    option.Some(instance) -> instance.defined_socket_count
    option.None -> quality.default_runes
  }
  let can_have = case instance {
    option.Some(instance) ->
      case instance.socket_count_max {
        0 -> quality.max_runes
        max -> max
      }
    option.None -> quality.max_runes
  }
  case row.power_level < formula.dataint01 {
    True -> 0
    False -> int.min(int.min(has, can_have), 8)
  }
}

pub fn every_armor_and_weapon_row_is_sent_as_version_1_with_a_type_in_each_counted_slot_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows =
    list.filter(item2.all(tables), fn(row) {
      let family = item2.item2_family_id(row)
      family == Item2FamilyId(1) || family == Item2FamilyId(2)
    })
  assert list.length(rows) == 37_492 as "the client's armor and weapon rows"
  let #(wrong, by_count) =
    list.fold(rows, #([], dict.new()), fn(found, row) {
      let #(wrong, by_count) = found
      let count = counted(tables:, row:)
      let words = unrolled(tables:, item2_id: item2.id(row).value, guid: 7)
      let wrong = case
        words.random_stats == no_choice
        && typed_up_to(rune_slots: words.rune_slots, count:)
      {
        True -> wrong
        False -> [item2.id(row).value, ..wrong]
      }
      let by_count = case row.power_level >= 5 {
        True ->
          dict.upsert(by_count, count, fn(held) { option.unwrap(held, 0) + 1 })
        False -> by_count
      }
      #(wrong, by_count)
    })
  assert wrong == []
    as {
      "rows sent wrongly: "
      <> int.to_string(list.length(wrong))
      <> ", the first "
      <> string.inspect(list.take(wrong, 5))
    }
  assert list.sort(dict.to_list(by_count), fn(a, b) { int.compare(a.0, b.0) })
    == [
      #(0, 1908),
      #(1, 11_189),
      #(2, 13_912),
      #(3, 8169),
      #(4, 1625),
      #(5, 192),
      #(6, 12),
    ]
    as "the rows of power level 5 or more by the slots the client counts"
}
