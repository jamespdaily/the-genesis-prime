//// A crafted item's values and the held item that keeps them, for the tests of what saves and
//// reads them.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import gleam/option.{type Option}
import support/fixture_tables
import support/vendor_support

/// The values of an item made with the power core Item2 84107, at 32 to a click of charge.
pub fn crafted(
  property_ids property_ids: List(Int),
  charges charges: List(Int),
  split split: Int,
  maker maker: Int,
) -> store.Crafted {
  store.Crafted(
    core_item2_id: Item2Id(fixture_tables.root("Item2", 84_107)),
    property_ids:,
    charges:,
    charge_step: 32,
    split:,
    crafter_character_id: maker,
  )
}

/// `crafted` with the properties 32 and 5, the first one click up and the second four back.
pub fn overcharged(split split: Int, maker maker: Int) -> store.Crafted {
  crafted(
    property_ids: [32, 5, 0, 0, 0],
    charges: [1, -4, 0, 0, 0],
    split:,
    maker:,
  )
}

/// One item of Item2 `item2_id` in the first bag slot, holding `crafted`.
pub fn held(
  guid guid: Int,
  item2_id item2_id: Int,
  crafted crafted: Option(store.Crafted),
) -> HeldItem {
  let item =
    vendor_support.in_bag(
      guid:,
      item2_id: fixture_tables.root("Item2", item2_id),
      index: 0,
      count: 1,
    )
  HeldItem(..item, words: ItemWords(..item.words, crafted:))
}
