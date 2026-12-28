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

/// Each item of `wanted`, with its amount, placed as `place` does it, one after the other in the
/// same bags: the placements in the order wanted, or the first item with no place and why.
pub fn place_all(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  size size: Int,
  wanted wanted: List(#(Item2Id, Int)),
  unix_ms unix_ms: Int,
) -> Result(List(store.Placed), #(Item2Id, Failure)) {
  list.try_fold(wanted, #(items, []), fn(so_far, want) {
    let #(items, placed) = so_far
    let #(item2_id, amount) = want
    place(tables:, items:, size:, item2_id:, amount:, item_flags: 0, unix_ms:)
    |> result.map(fn(done) { #(done.1, [done.0, ..placed]) })
    |> result.map_error(fn(failure) { #(item2_id, failure) })
  })
  |> result.map(fn(done) { list.reverse(done.1) })
}

/// `amount` of the Item2 placed in the bags of `size` slots that `items` fill, and the items
/// after the placement (a made stack has no guid yet, 0). A made stack holds `item_flags`,
/// and only a stack as bound as those is grown.
pub fn place(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  size size: Int,
  item2_id item2_id: Item2Id,
  amount amount: Int,
  item_flags item_flags: Int,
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
      words: store.ItemWords(
        ..store.plain_words,
        charges:,
        item_flags:,
        expires_at_unix_ms:,
      ),
      now_unix_ms: unix_ms,
      joins: True,
    )
  {
    Error(Nil) -> Error(NoRoom)
    Ok(#(grow, make)) ->
      Ok(#(
        store.Placed(item2_id:, grow:, make:),
        after(items:, item2_id:, limit:, grow:, make:),
      ))
  }
}

/// The items after stacks grow and new stacks are made (a made stack has no guid yet, 0). A
/// growth is matched by guid, so only a stack it can name is offered to it: one of this Item2
/// below the limit, among which at most one has no guid yet.
fn after(
  items items: List(HeldItem),
  item2_id item2_id: Item2Id,
  limit limit: Int,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
) -> List(HeldItem) {
  list.append(
    list.flat_map(items, fn(item) {
      case item.item2_id == item2_id && item.stack_count < limit {
        True -> inventory.grown(items: [item], grow:)
        False -> [item]
      }
    }),
    made_held(item2_id:, make:),
  )
}

/// The stacks a placement makes, as held items (a made stack has no guid yet, 0).
pub fn made_held(
  item2_id item2_id: Item2Id,
  make make: List(store.NewStack),
) -> List(HeldItem) {
  list.map(make, fn(stack) {
    store.HeldItem(
      item_guid: 0,
      item2_id:,
      location: stack.location,
      bag_index: stack.bag_index,
      stack_count: stack.stack_count,
      words: stack.words,
    )
  })
}
