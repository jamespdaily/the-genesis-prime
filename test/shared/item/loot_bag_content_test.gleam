//// The load's pure check of the loot bags' recorded contents
//// (`genesis_prime/shared/item/loot_bag_content` `select`) over the client's committed rows.
//// Expected values come from these places.
//// - CLAUDE.md: a missing row fails the load, naming table, id and rule.
//// - Item2 49996, 49988, 20587 and 37106 are rows of the committed fixture (the loot bag rule tests
////   read the same rows); Item2 4000000 and 4000001 are no rows.
//// - A record's weights are the counts of recorded openings that gave the item, in the order of
////   the load's query (bag, then item).

import genesis_prime/data/content/refusal.{Refusal, RowName}
import genesis_prime/shared/creature/creature_drop.{Drop}
import genesis_prime/shared/item/loot_bag_content.{Row}
import support/character_tables
import tools/owned_test

pub fn recorded_contents_table_names_only_existing_items_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // Rows that name only items the client's table holds make the contents, by bag.
  let assert Ok(contents) =
    loot_bag_content.select(
      rows: [
        Row(bag_item2_id: 49_996, item2_id: 49_988, drops: 39),
        Row(bag_item2_id: 49_996, item2_id: 20_587, drops: 39),
        Row(bag_item2_id: 37_106, item2_id: 37_106, drops: 87),
      ],
      tables:,
    )
    as "rows of items the table holds load"
  assert loot_bag_content.get(contents:, bag_item2_id: 49_996)
    == Ok([
      Drop(item2_id: 49_988, weight: 39),
      Drop(item2_id: 20_587, weight: 39),
    ])
    as "a bag's items keep the record's order and weights"
  assert loot_bag_content.get(contents:, bag_item2_id: 13_366) == Error(Nil)
    as "a bag with no row has no record"
  // A row naming an item or a bag the table lacks fails the load, naming the bag and the item.
  let assert Error(refusals) =
    loot_bag_content.select(
      rows: [
        Row(bag_item2_id: 49_996, item2_id: 4_000_000, drops: 5),
        Row(bag_item2_id: 4_000_001, item2_id: 49_988, drops: 1),
        Row(bag_item2_id: 37_106, item2_id: 37_106, drops: 87),
      ],
      tables:,
    )
    as "rows the client's tables lack refuse the load"
  assert refusals
    == [
      Refusal(
        table: "loot_bag_content",
        row: RowName("49996/4000000"),
        rule: "Item2 4000000 has no row in the client's table",
      ),
      Refusal(
        table: "loot_bag_content",
        row: RowName("4000001/49988"),
        rule: "Item2 4000001 has no row in the client's table",
      ),
    ]
    as "each refusal names its table, its bag and item, and the rule, in row order"
}
