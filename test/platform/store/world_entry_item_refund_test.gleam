//// The refund window left of the items a character holds at world entry
//// (`genesis_prime/character/world_entry`). Expected values come from these places.
//// - `0x140569d30`: the client starts an item's refund deadline from the 0x111 that adds it,
////   as the clock plus the window the record carries, and nothing else sends the window, so
////   the entry carries, for each stack inside its window, the milliseconds from the entry to
////   the end (at least 1), with its price as the first cost entry, and 0 for the window and
////   no entries for a stack with no refund or a closed one.
//// - The entry's time is the system time `world_entry_support.filetime`; an end is that time
////   in Unix milliseconds plus what the case adds.
//// - The items are the Novice set of the tests' class 4 and faction 167 and the stackable row
////   of `item_expiry_support`, bought at 67 credits each.

import character/world_entry_support
import genesis_prime/platform/store/store.{type HeldItem}
import gleam/int
import gleam/list
import gleam/option.{Some}
import shared/item/item_charge_support
import shared/item/item_expiry_support
import support/connection_rule_support as support
import support/fixture_tables
import tools/owned_test

/// The Unix milliseconds of the entry.
fn entry_unix_ms() -> Int {
  support.unix_ms_of_filetime(filetime: world_entry_support.filetime)
}

/// A stack in slot `bag_index` of the bag, bought for 67 credits each, whose refund ends at
/// `until`.
fn bought(
  guid guid: Int,
  bag_index bag_index: Int,
  until until: Int,
) -> HeldItem {
  let held =
    item_expiry_support.held(
      guid:,
      item2: item_expiry_support.stackable,
      location: 1,
      bag_index:,
      count: 5,
      expires_at_unix_ms: option.None,
    )
  store.HeldItem(
    ..held,
    words: store.ItemWords(
      ..held.words,
      refund: Some(store.Refund(
        until_unix_ms: until,
        unit_price: 67,
        currency_type_id: 1,
      )),
    ),
  )
}

/// The guid, window and first cost entry (kind, amount, currency) each held item's 0x111
/// carries at the entry, by guid.
fn sent_windows(
  items items: List(HeldItem),
) -> List(#(Int, Int, #(Int, Int, Int))) {
  let character =
    world_entry_support.character(class: 4, faction: 167, level: 1)
  let entry =
    item_charge_support.entry_of(
      tables: fixture_tables.shared(),
      held: list.append(world_entry_support.novice_items(character:), items),
      unset: [],
    )
  world_entry_support.items_added(frames: entry.frames)
  |> list.map(fn(added) {
    let item = added.held_item.item
    #(
      item.item_guid,
      item.refund_window_ms,
      #(
        item.refund_cost_0_kind,
        item.refund_cost_0_value_a,
        item.refund_cost_0_value_b,
      ),
    )
  })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  |> list.filter(fn(sent) { sent.0 > 7 && sent.0 < 1000 })
}

pub fn world_entry_sends_the_remaining_window_not_the_original_test() -> Nil {
  use <- owned_test.run(10_000)
  let now = entry_unix_ms()
  let two_hours = 7_200_000
  let items = [
    bought(guid: 31, bag_index: 0, until: now + two_hours),
    bought(guid: 32, bag_index: 1, until: now + 3_600_000),
    bought(guid: 33, bag_index: 2, until: now + 1),
    bought(guid: 34, bag_index: 3, until: now),
    bought(guid: 35, bag_index: 4, until: now - 5000),
    item_expiry_support.held(
      guid: 36,
      item2: item_expiry_support.stackable,
      location: 1,
      bag_index: 5,
      count: 3,
      expires_at_unix_ms: option.None,
    ),
  ]
  assert sent_windows(items:)
    == [
      #(31, two_hours, #(2, 67, 1)),
      #(32, 3_600_000, #(2, 67, 1)),
      #(33, 1, #(2, 67, 1)),
      #(34, 0, #(0, 0, 0)),
      #(35, 0, #(0, 0, 0)),
      #(36, 0, #(0, 0, 0)),
    ]
    as "each 0x111 carries the time to the stack's end, not the window it was bought with, 1 for an end 1 ms away, and 0 with no entries for an end that has come or no refund"
}
