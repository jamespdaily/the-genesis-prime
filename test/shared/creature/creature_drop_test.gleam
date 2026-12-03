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
