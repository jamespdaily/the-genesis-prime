//// The load's pure check of the drop lists (`genesis_prime/shared/creature/creature_drop`
//// `select`) over the client's committed rows. Expected values come from these places.
//// - CLAUDE.md: a missing row fails the load, naming table, id and rule.
//// - Creature2 28739 (Supplier Ingavak) and Item2 12078, 14838 and 20791 are rows of the
////   committed fixture (the vendor and item-price tests read the same rows); Creature2
////   200001 and Item2 4000000 are no rows.
//// - A list's weight total is the sum of its rows' drops, not its kills: the retail record
////   holds 158 lists whose drops sum below their kills.
//// - The Coldburrow Xenobreeder (Creature2 36884) page records eight items of weights 83, 12,
////   23, 4, 1, 1, 1 and 1, the first Xenobreeder's Head (Item2 6954), which starts quest 3783
////   (Item2 `quest2IdActivation`), an Exile quest (Quest2 `questPlayerFactionEnum` 0).
//// - The Xenobreeder page's Item2 14516 holds flags 0x4000, so the load leaves it out and the
////   list's weights are 83, 12, 4, 1, 1, 1 and 1 (total 103).
//// - Item2 12078 is deprecated (`item_property.is_deprecated`) and 14838 and 20791 are not.
//// - `only` (issue 1745): a pick falls at the point `word x total_weight / 2^32` of the weights
////   in order (`pick`), so the word 2^32 - 1 falls at total - 1 for any total up to 2^32, and the
////   first word of an item's share after a share of `w` of a total `t` is the ceiling of
////   `w x 2^32 / t`. The weights stay the retail record's counts of kills that dropped the item:
////   a drop that is left out is not made up for by another's weight.

import character/character_loot_support as loot
import genesis_prime/character/quest/quest_start_item
import genesis_prime/data/content/refusal.{Refusal, RowId, RowName}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/shared/creature/creature_drop.{
  type DropList, Drop, DropList, Row,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/character_tables
import tools/owned_test

fn item_row(
  creature creature: Int,
  list list: Int,
  item item: Int,
  drops drops: Int,
) -> creature_drop.Row {
  Row(
    creature_id: creature,
    list_id: list,
    kills: 20,
    rank_guess: False,
    item2_id: Some(item),
    drops: Some(drops),
  )
}

pub fn the_load_check_names_the_list_that_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = character_tables.shared()
  // a good list becomes a DropList whose total is the sum of its weights
  let assert Ok(lists) =
    creature_drop.select(
      rows: [
        item_row(creature: 28_739, list: 7, item: 14_838, drops: 5),
        item_row(creature: 28_739, list: 7, item: 20_791, drops: 3),
      ],
      tables:,
    )
    as "a list of known rows loads"
  assert creature_drop.get(lists:, creature_id: 28_739)
    == Ok(DropList(
      creature_id: 28_739,
      observed_kills: 20,
      drops: [Drop(14_838, 5), Drop(20_791, 3)],
      total_weight: 8,
      rank_guess: False,
    ))
    as "the total is 5 + 3, not the 20 kills"
  assert creature_drop.get(lists:, creature_id: 12_078) == Error(Nil)
    as "a creature with no list has none"
  // an empty read is a valid load
  let assert Ok(empty) = creature_drop.select(rows: [], tables:)
  assert creature_drop.creatures(lists: empty) == []
  // an item with no Item2 row, a creature with no Creature2 row, a list with no row
  let assert Error(refusals) =
    creature_drop.select(
      rows: [
        item_row(creature: 28_739, list: 7, item: 4_000_000, drops: 5),
        item_row(creature: 200_001, list: 8, item: 12_078, drops: 1),
        Row(
          creature_id: 73_464,
          list_id: 9,
          kills: 20,
          rank_guess: False,
          item2_id: None,
          drops: None,
        ),
      ],
      tables:,
    )
    as "rows the client's tables lack refuse the load"
  assert refusals
    == [
      Refusal(
        table: "creature_drop",
        row: RowName("7/4000000"),
        rule: "Item2 4000000 has no row in the client's table",
      ),
      Refusal(
        table: "creature_drop_list",
        row: RowId(8),
        rule: "Creature2 200001 has no row in the client's table",
      ),
      Refusal(
        table: "creature_drop_list",
        row: RowId(9),
        rule: "the list has no row",
      ),
    ]
    as "each refusal names its table, its list or row and the rule, in row order"
}

fn list_of(
  weights weights: List(#(Int, Int)),
  kills kills: Int,
) -> creature_drop.DropList {
  let drops = list.map(weights, fn(w) { Drop(item2_id: w.0, weight: w.1) })
  DropList(
    creature_id: 28_739,
    observed_kills: kills,
    drops:,
    total_weight: list.fold(drops, 0, fn(sum, drop) { sum + drop.weight }),
    rank_guess: False,
  )
}

pub fn the_pick_follows_the_shares_by_the_entropy_test() -> Nil {
  use <- owned_test.run(5000)
  // Weights 5 and 3 of a total of 8: the first item owns the first 5/8 of the 32-bit words,
  // so the words below 5 x 2^32 / 8 = 2,684,354,560 pick it and the others pick the second.
  let two = list_of(weights: [#(12_078, 5), #(14_838, 3)], kills: 20)
  list.each(
    [
      #(0, 12_078),
      #(1, 12_078),
      #(2_684_354_559, 12_078),
      #(2_684_354_560, 14_838),
      #(4_294_967_295, 14_838),
    ],
    fn(row) {
      assert creature_drop.pick(list: two, entropy: <<row.0:size(32)>>) == row.1
        as { "the word " <> int.to_string(row.0) }
    },
  )
  // A list of one item gives it for every word.
  let one = list_of(weights: [#(12_078, 1)], kills: 1)
  assert creature_drop.pick(list: one, entropy: <<0:32>>) == 12_078
  assert creature_drop.pick(list: one, entropy: <<4_294_967_295:32>>) == 12_078
  // Only the first four bytes are read: the share is the same whatever follows them.
  assert creature_drop.pick(list: two, entropy: <<2_684_354_560:32, 0:32>>)
    == 14_838
  // Over many words the picks follow the weights: 8,000 words spread evenly over 2^32 give
  // the first item 5,000 times and the second 3,000.
  let picks =
    list.index_map(list.repeat(Nil, 8000), fn(_, n) {
      creature_drop.pick(list: two, entropy: <<{ n * 536_871 }:size(32)>>)
    })
  assert list.count(picks, fn(item) { item == 12_078 }) == 5000
    as "the first item is picked by its share, 5 of 8"
}

pub fn the_pick_never_falls_in_an_empty_interval_test() -> Nil {
  use <- owned_test.run(5000)
  // The list's drops sum to 7 but its page recorded 50 kills (158 real lists sum below their
  // kills): the pick draws over the 7, so each item owns a share of the 32-bit words with no
  // gap, at every cumulative boundary 1, 3 and 7, and the largest word still picks the last.
  let three =
    list_of(weights: [#(12_078, 1), #(14_838, 2), #(20_791, 4)], kills: 50)
  assert three.total_weight == 7
  let first_word_past = fn(cumulative) {
    { cumulative * 4_294_967_296 + 7 - 1 } / 7
  }
  list.each([#(1, 12_078, 14_838), #(3, 14_838, 20_791)], fn(boundary) {
    let word = first_word_past(boundary.0)
    assert creature_drop.pick(list: three, entropy: <<{ word - 1 }:size(32)>>)
      == boundary.1
      as { "the word before the boundary " <> int.to_string(boundary.0) }
    assert creature_drop.pick(list: three, entropy: <<word:size(32)>>)
      == boundary.2
      as { "the word at the boundary " <> int.to_string(boundary.0) }
  })
  assert creature_drop.pick(list: three, entropy: <<4_294_967_295:32>>)
    == 20_791
    as "the largest word picks the last item, not a kill past the weights"
  assert creature_drop.pick(list: three, entropy: <<0:32>>) == 12_078
}

/// A list of three items, as the retail record gives a creature's page.
fn three() -> DropList {
  DropList(
    creature_id: 28_739,
    observed_kills: 20,
    drops: [Drop(12_078, 5), Drop(14_838, 3), Drop(20_791, 2)],
    total_weight: 10,
    rank_guess: False,
  )
}

pub fn only_leaves_the_kept_items_and_recomputes_the_total_weight_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Some(kept) =
    creature_drop.only(list: three(), keep: fn(item) { item != 14_838 })
    as "two items are left"
  assert kept.total_weight == 7
    && kept.drops == [Drop(12_078, 5), Drop(20_791, 2)]
    as "the total is 5 + 2, the sum of the weights left"
  // The words at the edges of each share, and the first and last word there are.
  let second_share = loot.first_word_at(point: 5, total: 7)
  assert second_share == 3_067_833_783
    as "the first word of the second item's share of 7 is the ceiling of 5 x 2^32 / 7"
  list.each(
    [
      #(0, 12_078),
      #(second_share - 1, 12_078),
      #(second_share, 20_791),
      #(4_294_967_295, 20_791),
    ],
    fn(row) {
      assert creature_drop.pick(list: kept, entropy: <<row.0:size(32)>>)
        == row.1
        as {
          "word " <> int.to_string(row.0) <> " picks a kept item by its weight"
        }
    },
  )
  // The item that was left out is never the pick, at any edge of the full list's shares.
  list.each(
    [
      0,
      loot.first_word_at(point: 5, total: 10),
      loot.first_word_at(point: 8, total: 10),
    ],
    fn(word) {
      assert creature_drop.pick(list: kept, entropy: <<word:size(32)>>)
        != 14_838
    },
  )
}

pub fn only_with_nothing_kept_gives_no_list_and_never_reaches_pick_test() -> Nil {
  use <- owned_test.run(5000)
  assert creature_drop.only(list: three(), keep: fn(_) { False }) == None
    as "pick on a list with no item panics, so a list with none left is no list"
  assert creature_drop.only(list: three(), keep: fn(_) { True })
    == Some(three())
    as "a list that keeps every item is the list as it was"
}

pub fn only_keeps_the_order_and_weights_of_the_rest_test() -> Nil {
  use <- owned_test.run(5000)
  let list = DropList(..three(), observed_kills: 31, rank_guess: True)
  let assert Some(kept) =
    creature_drop.only(list:, keep: fn(item) { item != 12_078 })
  assert kept
    == DropList(
      creature_id: 28_739,
      observed_kills: 31,
      drops: [Drop(14_838, 3), Drop(20_791, 2)],
      total_weight: 5,
      rank_guess: True,
    )
    as "the weights are the record's counts as recorded, in the record's order, and the page's kills and rank guess stay"
}

fn xenobreeder_list() -> DropList {
  let assert Ok(list) =
    creature_drop.get(
      lists: loot.lists_for(creature: 36_884, items: loot.xenobreeder_page),
      creature_id: 36_884,
    )
    as "the page is a list"
  list
}

pub fn a_faction_filter_on_a_drop_list_keeps_the_recorded_weights_and_none_when_all_are_withheld_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let allowed = fn(faction) {
    fn(item) { quest_start_item.allows(tables:, faction:, item: Item2Id(item)) }
  }
  let page = xenobreeder_list()
  assert page.total_weight == 103
    as "the page's 126 less the deprecated item 14516's 23"
  // A Dominion player: the Head is out, the six others keep their recorded weights in order.
  let assert Some(dominion) = creature_drop.only(list: page, keep: allowed(166))
    as "six items are left"
  assert dominion.drops
    == list.filter_map(list.drop(loot.xenobreeder_page, 1), fn(item) {
      case item.0 {
        14_516 -> Error(Nil)
        _ -> Ok(Drop(item.0, item.1))
      }
    })
    && dominion.total_weight == 20
    as "the weights are the record's and the total is their sum, 103 less the Head's 83"
  // An Exile player keeps the whole page.
  assert creature_drop.only(list: page, keep: allowed(167)) == Some(page)
    as "the Head is the Exile quest's: an Exile player's page is the page as it was"
  // The words that picked the Head spread over the rest by the rest's weights.
  list.each([0, 4_294_967_295], fn(word) {
    assert creature_drop.pick(list: dominion, entropy: <<word:size(32)>>)
      != 6954
  })
  // A list of the Head alone has nothing left for a Dominion player.
  let head_alone = DropList(..page, drops: [Drop(6954, 83)], total_weight: 83)
  assert creature_drop.only(list: head_alone, keep: allowed(166)) == None
    as "every item withheld: no list, which never reaches pick"
}

pub fn only_keeps_other_weights_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  // 12078 is deprecated; 14838 and 20791 are not. List 7 mixes them, list 8 holds the deprecated
  // item alone, list 9 holds 14838 alone.
  let assert Ok(lists) =
    creature_drop.select(
      rows: [
        item_row(creature: 28_739, list: 7, item: 12_078, drops: 5),
        item_row(creature: 28_739, list: 7, item: 14_838, drops: 3),
        item_row(creature: 28_739, list: 7, item: 20_791, drops: 2),
        item_row(creature: 10_125, list: 8, item: 12_078, drops: 4),
        item_row(creature: 11_705, list: 9, item: 14_838, drops: 1),
      ],
      tables:,
    )
    as "a list of deprecated items loads: its rows are left out, not refused"
  let assert Ok(kept) = creature_drop.get(lists:, creature_id: 28_739)
    as "the mixed list is a list"
  assert kept.drops == [Drop(14_838, 3), Drop(20_791, 2)]
    && kept.total_weight == 5
    as "14838 and 20791 keep the weights 3 and 2 the record gives, in order"
  list.each([0, 2_576_980_377, 4_294_967_295], fn(word) {
    assert creature_drop.pick(list: kept, entropy: <<word:size(32)>>) != 12_078
      as "no word picks the deprecated item"
  })
  assert creature_drop.get(lists:, creature_id: 10_125) == Error(Nil)
    as "a list of deprecated items only is no list, so its creature owes no draw"
  assert creature_drop.creatures(lists:) |> list.sort(int.compare)
    == [11_705, 28_739]
    as "the plain lists stay"
}
