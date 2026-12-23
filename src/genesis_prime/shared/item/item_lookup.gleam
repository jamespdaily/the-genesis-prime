//// Finding held items among the character's: by the place one is held at, by its guid, or all but
//// some guids.

import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/platform/store/store.{type HeldItem}
import gleam/list
import gleam/option.{type Option}
import gleam/set.{type Set}

/// The items but those held under `guids`.
pub fn without(
  items items: List(HeldItem),
  guids guids: Set(Int),
) -> List(HeldItem) {
  list.filter(items, fn(item) { !set.contains(guids, item.item_guid) })
}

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
