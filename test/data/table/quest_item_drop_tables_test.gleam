//// The quest items a drop leaves out for a player who does not need them
//// (`genesis_prime/character/quest/collect_source` `quest_item`), over the client's tables.
//// Expected values come from these places.
//// - `Item2Family` 24 is the client's "Quest Item" family (localized text 190358). An item of it
////   that a type 4 objective (`QuestObjective.type.4`) names is a quest item the drop gives only
////   to a player who needs it (Jim's decision of 2026-12-03).
//// - Item2 6998 (quest 3777's objective 4859), 13391 (quest 5474's 8080), 16136 (quest 6571's
////   10224) and 20785 (quest 7422's 13917) are of family 24 and named by those objectives.
//// - Item2 12542, 14781, 38769, 40490 and 13567 are named by type 4 objectives and are of other
////   families, so a drop gives them to anyone.
//// - A load without Item2Family 24 fails with the derivation's name and the reason.
//// The real-table check skips where `GENESIS_NO_CLIENT=1`.

import genesis_prime/character/loot_holder
import genesis_prime/character/quest/collect_source
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/platform/store/store.{type HeldItem}
import gleam/int
import gleam/list
import gleam/set
import support/client_tables
import support/fixture_tables
import support/quest_support
import tools/owned_test
import unitest

/// The items of family 24 that some type 4 objective names, read from the two tables here and
/// not from the derivation under test.
fn named_family_24(tables tables: table_store.Tables) -> List(Int) {
  let named =
    quest_objective.all(tables)
    |> list.filter_map(fn(row) {
      objective_kind.collected_item(objective_kind.of_row(row))
    })
    |> list.map(fn(item) { item.value })
    |> set.from_list
  item2.all(tables)
  |> list.filter(fn(row) { row.item2_family_id == 24 })
  |> list.map(fn(row) { item2.id(row).value })
  |> list.filter(fn(item) { set.contains(named, item) })
}

pub fn every_family_24_item_with_a_type_4_link_is_refused_to_a_player_who_does_not_need_it_test() -> Nil {
  use <- owned_test.run(600_000)
  // A load without the family's row fails, naming the derivation.
  let assert Ok(without) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "Item2Family",
      id: 24,
    )
    as "the fixture holds Item2Family 24"
  let assert Error(table_store.DerivationFailed(name:, reason:)) =
    fixture_tables.load(rows: without)
    as "a load without the Quest Item family fails"
  assert name == "QuestItems"
  assert reason
    == "the table Item2Family has no row 24, the client's Quest Item family"
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let nobody = quest_support.view_of(rows: [])
  let none: List(HeldItem) = []
  let named = named_family_24(tables:)
  assert named != []
    as "the client's tables have quest items that objectives name"
  list.each(named, fn(item) {
    assert collect_source.quest_item(tables:, item: Item2Id(item))
      as { "item " <> int.to_string(item) <> " is a quest item" }
    assert !collect_source.rollable(
      view: nobody,
      tables:,
      items: none,
      holding: loot_holder.empty(),
      item: Item2Id(item),
      materials: [],
    )
      as {
        "item "
        <> int.to_string(item)
        <> " is refused to a player with no quest"
      }
  })
  list.each([6998, 13_391, 16_136, 20_785], fn(item) {
    assert list.contains(named, item)
      as { "item " <> int.to_string(item) <> " is named by a type 4 objective" }
  })
  // Each item that is not of the family is rolled for a player with no quest, whatever
  // names it: the refusal is by family and link together.
  assert list.all(item2.all(tables), fn(row) {
    let item = item2.id(row).value
    list.contains(named, item)
    == !collect_source.rollable(
      view: nobody,
      tables:,
      items: none,
      holding: loot_holder.empty(),
      item: Item2Id(item),
      materials: [],
    )
  })
    as "an item is refused exactly when it is of family 24 and a type 4 objective names it"
}
