//// Held items for a test that names only the fields it is about:
//// `store.HeldItem(..item_builder.held_item(), item2_id: Item2Id(5))`. The words of an item are
//// built over `store.plain_words` the same way. A new field of the record gets its test default
//// here.

import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem}

/// One item of a stack of one in the first bag slot, with `store.plain_words`: guid 1 of
/// Item2 1.
pub fn held_item() -> HeldItem {
  HeldItem(
    item_guid: 1,
    item2_id: Item2Id(1),
    location: 1,
    bag_index: 0,
    stack_count: 1,
    words: store.plain_words,
  )
}

/// The item the store holds for a stack it was asked to make: the stack's place, count and
/// words, under the guid the store gave it. It states every field of the record, for a test
/// whose item takes each one from elsewhere.
pub fn made(
  item_guid item_guid: Int,
  item2_id item2_id: Item2Id,
  stack stack: store.NewStack,
) -> HeldItem {
  HeldItem(
    item_guid:,
    item2_id:,
    location: stack.location,
    bag_index: stack.bag_index,
    stack_count: stack.stack_count,
    words: stack.words,
  )
}
