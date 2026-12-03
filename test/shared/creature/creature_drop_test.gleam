//// The load's pure check of the drop lists (`genesis_prime/shared/creature/creature_drop`
//// `select`) over the client's committed rows. Expected values come from these places.
//// - CLAUDE.md: a missing row fails the load, naming table, id and rule.
//// - Creature2 28739 (Supplier Ingavak) and Item2 12078, 14838 and 20791 are rows of the
////   committed fixture (the vendor and item-price tests read the same rows); Creature2
////   200001 and Item2 4000000 are no rows.
//// - A list's weight total is the sum of its rows' drops, not its kills: the retail record
////   holds 158 lists whose drops sum below their kills.

import genesis_prime/data/content/refusal.{Refusal, RowId, RowName}
import genesis_prime/shared/creature/creature_drop.{Drop, DropList, Row}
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
        item_row(creature: 28_739, list: 7, item: 12_078, drops: 5),
        item_row(creature: 28_739, list: 7, item: 14_838, drops: 3),
      ],
      tables:,
    )
    as "a list of known rows loads"
  assert creature_drop.get(lists:, creature_id: 28_739)
    == Ok(DropList(
      creature_id: 28_739,
      observed_kills: 20,
      drops: [Drop(12_078, 5), Drop(14_838, 3)],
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
