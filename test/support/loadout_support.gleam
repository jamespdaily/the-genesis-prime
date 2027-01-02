//// The item messages a test plants for a scripted client's loadout: an item as the client's
//// reader takes it, and the 0x111 that adds it.

import genesis_prime/data/message/float32
import genesis_prime/data/message/held_item.{HeldItem}
import genesis_prime/data/message/item_added
import genesis_prime/data/message/shared_item.{type SharedItem, SharedItem}
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// An item at a location and bag index, its id its guid.
pub fn item(
  location location: Int,
  index index: Int,
  id id: Int,
) -> SharedItem {
  SharedItem(
    item_guid: id,
    crafter_character_id: 0,
    item_id: id,
    location:,
    bag_index: index,
    stack_count: 1,
    charges: 0,
    random_stats: 0,
    rune_slots: 0,
    field_10: 0,
    durability: float32.to_bits(1.0),
    dye_channels: 0,
    item_flags: 0,
    refund_window_ms: 0,
    time_left_ms: 0,
    soulbound_trade_window_ms: 0,
    refund_cost_0_kind: 0,
    refund_cost_0_value_a: 0,
    refund_cost_0_value_b: 0,
    refund_cost_1_kind: 0,
    refund_cost_1_value_a: 0,
    refund_cost_1_value_b: 0,
    budget_item_id: 0,
    stat_multipliers: [],
    socketed_rune_item_ids: [],
    field_27: 0,
  )
}

/// The 0x111 of an item worn at this bag index (location 0), as an entry tells it.
pub fn worn(index index: Int, id id: Int) -> Frame {
  added(item: item(location: 0, index:, id:))
}

pub fn added(item item: SharedItem) -> Frame {
  added_for(item:, reason: 49)
}

/// The 0x111 that adds the item for this reason (15 is a creature's drop, 49 the entry's).
pub fn added_for(item item: SharedItem, reason reason: Int) -> Frame {
  let assert Ok(body) =
    item_added.encode(item_added.ItemAdded(held_item: HeldItem(item:, reason:)))
    as "0x111 encodes"
  Frame(message_id: item_added.message_id, body:)
}
