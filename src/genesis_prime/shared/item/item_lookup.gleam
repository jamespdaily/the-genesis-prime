//// Finding a held item in the character's items: by the place it is held at, or by its guid.

import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/platform/store/store.{type HeldItem}
import gleam/list
import gleam/option.{type Option}

/// The item held under `guid`, if any.
pub fn held_with_guid(
  items items: List(HeldItem),
  guid guid: Int,
) -> Option(HeldItem) {
  list.find(items, fn(item) { item.item_guid == guid }) |> option.from_result
}

/// The item held at the place, if any: the first of the items at that location and bag
/// index.
pub fn held_at(
  items items: List(HeldItem),
  place place: ItemPlace,
) -> Result(HeldItem, Nil) {
  list.find(items, fn(item) {
    item.location == place.location && item.bag_index == place.bag_index
  })
}
