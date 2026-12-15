//// Where one given item goes in the bags, as a quest reward and a daily login claim give it: the
//// stacks of its Item2 that grow and the new stacks, each against the items as the placements
//// before it left them. The reward gives the item with the table's charges and its expiry.

import genesis_prime/character/item/inventory
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_property
import gleam/list
import gleam/option.{None}
import gleam/result

/// Why an item is not placed.
pub type Failure {
  /// The bags have no room for all of it.
  NoRoom
  /// The tables do not give the item's stack limit, charges or expiry; `text` says why.
  Unread(text: String)
}

/// The most of the Item2 one stack holds: 1 when the tables give no limit.
pub fn stack_limit(
  tables tables: table_store.Tables,
  item2_id item2_id: Item2Id,
) -> Result(Int, Failure) {
  item_property.stack_limit(tables:, item2_id: item2_id.value)
  |> result.map(option.unwrap(_, 1))
  |> result.map_error(fn(error) { Unread(text: item_property.describe(error:)) })
}

/// `amount` of the Item2 placed in the bags of `size` slots that `items` fill, and the items
/// after the placement (a made stack has no guid yet, 0).
pub fn place(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  size size: Int,
  item2_id item2_id: Item2Id,
  amount amount: Int,
  unix_ms unix_ms: Int,
) -> Result(#(store.Placed, List(HeldItem)), Failure) {
  let unread = fn(error) { Unread(text: item_property.describe(error:)) }
  use limit <- result.try(stack_limit(tables:, item2_id:))
  use charges <- result.try(
    item_property.max_charges(tables:, item2_id: item2_id.value)
    |> result.map_error(unread),
  )
  use expires_at_unix_ms <- result.try(
    item_expiry.made_at(tables:, item2_id:, kept: None, now_unix_ms: unix_ms)
    |> result.map_error(unread),
  )
  case
    inventory.placed(
      items:,
      item2_id:,
      size:,
      limit:,
      wanted: amount,
      words: store.ItemWords(..store.plain_words, charges:, expires_at_unix_ms:),
      now_unix_ms: unix_ms,
      joins: True,
    )
  {
    Error(Nil) -> Error(NoRoom)
    Ok(#(grow, make)) ->
      Ok(#(
        store.Placed(item2_id:, grow:, make:),
        after(items:, item2_id:, grow:, make:),
      ))
  }
}

/// The items after stacks grow and new stacks are made (a made stack has no guid yet, 0).
fn after(
  items items: List(HeldItem),
  item2_id item2_id: Item2Id,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
) -> List(HeldItem) {
  list.append(
    inventory.grown(items:, grow:),
    list.map(make, fn(stack) {
      store.HeldItem(
        item_guid: 0,
        item2_id:,
        location: stack.location,
        bag_index: stack.bag_index,
        stack_count: stack.stack_count,
        words: stack.words,
      )
    }),
  )
}
