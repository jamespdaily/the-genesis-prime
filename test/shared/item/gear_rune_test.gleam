//// What a worn item's runes give. A rune gives the stats of its own Item2 row, unchanged, in
//// every item (`0x14040cba0`, `0x14040f710`, `0x140445320`): Item2 78240 gives 80.0 of
//// UnitProperty2 34 (its ItemBudget share 1.0, the rune curve 8.0 at its item level 10 and the
//// property's value of 10.0 a point).

import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import genesis_prime/shared/item/durability
import genesis_prime/shared/item/gear
import gleam/dict
import gleam/result
import support/fixture_tables
import support/rune_support
import tools/owned_test

pub fn a_worn_items_rune_adds_its_own_stats_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let given = fn(item: HeldItem) {
    gear.of_items(tables:, items: [item], level: 50).properties.budget
    |> dict.get(UnitProperty2Id(34))
    |> result.unwrap(0.0)
  }
  let added = fn(empty, filled) { given(filled) -. given(empty) }
  let legs = rune_support.worn(guid: 60, item2_id: 11_642, index: 1)
  let chest = rune_support.worn(guid: 60, item2_id: 69_754, index: 0)
  let filled_legs =
    rune_support.holding(
      item: legs,
      types: [rune_support.fire, rune_support.fire],
      ids: [78_240, 0],
    )
  let filled_chest =
    rune_support.holding(
      item: chest,
      types: [
        rune_support.fusion,
        rune_support.fire,
        rune_support.fire,
        rune_support.fire,
        rune_support.fire,
      ],
      ids: [
        78_240,
        0,
        0,
        0,
        0,
      ],
    )
  assert added(legs, filled_legs) == 80.0 as "in an item of item level 10"
  assert added(chest, filled_chest) == 80.0 as "in an item of item level 100"
  let broken = fn(item: HeldItem) {
    HeldItem(
      ..item,
      words: ItemWords(
        ..item.words,
        durability_lost: durability.most_of(tables:, item:),
      ),
    )
  }
  assert given(broken(filled_chest)) == 0.0 as "a broken item gives none"
  let misfit =
    rune_support.holding(
      item: legs,
      types: [rune_support.water, rune_support.water],
      ids: [78_240, 0],
    )
  assert added(legs, misfit) == 0.0 as "a rune that no longer fits gives none"
}
