//// The frames that tell the client a held item came, changed count or charges, or went, and
//// the reason code each carries (`Item.CodeEnumItemUpdateReason`). Both the character's
//// inventory and the unit's item spend build them.
////
//// ```
//// a held item or a guid and a count ─▶ the 0x111, 0x17F, 0xCA, 0x1A7 or 0x148 frame
//// ```

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/held_item
import genesis_prime/data/message/item_added.{ItemAdded}
import genesis_prime/data/message/item_charges_changed.{ItemChargesChanged}
import genesis_prime/data/message/item_count_changed.{ItemCountChanged}
import genesis_prime/data/message/item_durability_changed.{ItemDurabilityChanged}
import genesis_prime/data/message/item_removed.{ItemRemoved}
import genesis_prime/data/message/shared_item.{type SharedItem, SharedItem}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/durability
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/item/sent_words
import gleam/list
import gleam/option.{type Option, None, Some}

/// The kind of a refund entry that is an amount a in the currency type b (`0x140569d30.refund`).
const refund_amount_kind = 2

/// The reason of the frames that tell a spent charge, a lowered stack or the removal of
/// the last of either: 1 ConsumeCharge (`Item.CodeEnumItemUpdateReason`).
pub const consume_charge = 1

/// The reason of the frames that tell the removal of an item opened as a loot bag and the item
/// it gave: 5 Salvage (`Item.CodeEnumItemUpdateReason`), the reason that raises the client's
/// "You receive" toast.
pub const salvage = 5

/// The reason of the frames that tell a quest's items: 8 Quest (`Item.CodeEnumItemUpdateReason`),
/// which writes no loot line.
pub const quest = 8

/// The reason of the item frames of a resource conversion
/// (`Item.CodeEnumItemUpdateReason` ResourceConversion).
pub const resource_conversion = 12

/// The reason of the frames that tell an item given by an account: 10 Script
/// (`Item.CodeEnumItemUpdateReason`). A marked guess for a daily login claim and a take of the
/// account inventory; the client's list of reasons has none for either.
pub const script = 10

/// The reason of the frames that tell the items a swap gave and got: 23 Trade
/// (`Item.CodeEnumItemUpdateReason`).
pub const trade = 23

/// The reason Auction of an item that went to the commodity exchange
/// (`Item.CodeEnumItemUpdateReason`).
pub const auction = 13

/// The reason of the frames that tell the materials a craft took and the item it made: 17
/// Crafting (`Item.CodeEnumItemUpdateReason`).
pub const crafting = 17

/// The reason of the frames that tell an item sent in a mail or taken from one: 20 Mail
/// (`Item.CodeEnumItemUpdateReason`).
pub const mail = 20

/// The reason of the frames that tell an item moved between the bags and the guild bank: 22
/// GuildBank (`Item.CodeEnumItemUpdateReason`).
pub const guild_bank = 22

/// 0x111 for a stored item, added for `reason`, as `shared_item_of` reads it.
pub fn held_item_frame(
  tables tables: table_store.Tables,
  item item: store.HeldItem,
  now_unix_ms now_unix_ms: Int,
  reason reason: Int,
) -> Frame {
  added_frame(shared_item_of(tables:, item:, now_unix_ms:), reason:)
}

/// A stored item as the client keeps one, with its stored words (see `shared_item`), the
/// random-stat and rune slot words as `sent_words.of` gives them, and as its time left its
/// moment less `now_unix_ms`.
pub fn shared_item_of(
  tables tables: table_store.Tables,
  item item: store.HeldItem,
  now_unix_ms now_unix_ms: Int,
) -> SharedItem {
  let sent =
    sent_words.of(
      tables:,
      item2_id: item.item2_id,
      item_guid: item.item_guid,
      words: item.words,
    )
  shared_item(
    item_guid: item.item_guid,
    item_id: item.item2_id.value,
    location: item.location,
    bag_index: item.bag_index,
    stack_count: item.stack_count,
    sent:,
    charges: item.words.charges,
    item_flags: item.words.item_flags,
    time_left_ms: item_expiry.time_left_ms(
      expires_at_unix_ms: item.words.expires_at_unix_ms,
      now_unix_ms:,
    ),
    refund: item_refund.offer(words: item.words, now_unix_ms:),
    durability: durability.fraction(
      most: durability.most_of(tables:, item:),
      lost: item.words.durability_lost,
    ),
  )
}

/// 0x111 for an item the character holds, added for `reason` (see `shared_item`).
pub fn item_added_frame(
  item_guid item_guid: Int,
  item_id item_id: Int,
  location location: Int,
  bag_index bag_index: Int,
  stack_count stack_count: Int,
  sent sent: sent_words.SentWords,
  charges charges: Int,
  item_flags item_flags: Int,
  time_left_ms time_left_ms: Int,
  refund refund: Option(item_refund.Offer),
  durability durability: Float,
  reason reason: Int,
) -> Frame {
  added_frame(
    shared_item(
      item_guid:,
      item_id:,
      location:,
      bag_index:,
      stack_count:,
      sent:,
      charges:,
      item_flags:,
      time_left_ms:,
      refund:,
      durability:,
    ),
    reason:,
  )
}

fn added_frame(item: SharedItem, reason reason: Int) -> Frame {
  let body =
    bit_stream.must(
      ItemAdded(held_item: held_item.HeldItem(item:, reason:)),
      item_added.encode,
    )
  Frame(message_id: item_added.message_id, body:)
}

/// An item with the fraction `durability` of its most durability left
/// (`opcode.0x111.durability`; 1.0 for an ability), its random-stat word
/// (`opcode.0x111.shared_item_random_stats`) and rune slot word (`opcode.0x111.rune_words`;
/// both 0 for an ability), the charges it has left (`opcode.0x111.charges`; 0 for an ability,
/// which has none), its flags byte (`opcode.0x111.shared_item_unnamed`; 0 for an ability) and
/// the milliseconds it has left to run out (`opcode.0x111.time_left`; 0 for an item that does
/// not, and for an ability). Every other value the client's code does not name is 0
/// (`opcode.0x111.shared_item_unnamed`), the lists empty.
fn shared_item(
  item_guid item_guid: Int,
  item_id item_id: Int,
  location location: Int,
  bag_index bag_index: Int,
  stack_count stack_count: Int,
  sent sent: sent_words.SentWords,
  charges charges: Int,
  item_flags item_flags: Int,
  time_left_ms time_left_ms: Int,
  refund refund: Option(item_refund.Offer),
  durability durability: Float,
) -> SharedItem {
  let #(window_ms, kind, amount, currency_type_id) = case refund {
    Some(item_refund.Offer(window_ms:, unit_price:, currency_type_id:)) -> #(
      window_ms,
      refund_amount_kind,
      unit_price,
      currency_type_id,
    )
    None -> #(0, 0, 0, 0)
  }
  SharedItem(
    item_guid:,
    crafter_character_id: sent.crafter_character_id,
    item_id:,
    location:,
    bag_index:,
    stack_count:,
    charges:,
    random_stats: sent.random_stats,
    rune_slots: sent.rune_slots,
    field_10: 0,
    durability: float32.to_bits(durability),
    dye_channels: 0,
    item_flags:,
    refund_window_ms: window_ms,
    time_left_ms:,
    soulbound_trade_window_ms: 0,
    refund_cost_0_kind: kind,
    refund_cost_0_value_a: amount,
    refund_cost_0_value_b: currency_type_id,
    refund_cost_1_kind: 0,
    refund_cost_1_value_a: 0,
    refund_cost_1_value_b: 0,
    budget_item_id: sent.core_item2_id,
    stat_multipliers: sent.multipliers,
    socketed_rune_item_ids: sent.rune_item_ids,
    field_27: 0,
  )
}

/// The 0x17F that gives a held item's stack its new count, with the reason the client
/// shows the change for.
pub fn count_changed_frame(
  guid guid: Int,
  count count: Int,
  reason reason: Int,
) -> Frame {
  let body =
    bit_stream.must(
      ItemCountChanged(item_guid: guid, count:, reason:),
      item_count_changed.encode,
    )
  Frame(message_id: item_count_changed.message_id, body:)
}

/// The frames of a placement the store saved, for `reason`: the 0x111 of each stack made, then
/// the 0x17F of each stack that grew.
pub fn placed_frames(
  tables tables: table_store.Tables,
  made made: List(store.HeldItem),
  grow grow: List(store.StackGrowth),
  now_unix_ms now_unix_ms: Int,
  reason reason: Int,
) -> List(Frame) {
  list.append(
    list.map(made, fn(stack) {
      held_item_frame(tables:, item: stack, now_unix_ms:, reason:)
    }),
    list.map(grow, fn(growth) {
      count_changed_frame(
        guid: growth.item_guid,
        count: growth.new_count,
        reason:,
      )
    }),
  )
}

/// The frames of a saved write that grows before it makes: the 0x17F of each stack that grew,
/// then the 0x111 of each made.
pub fn grown_then_made_frames(
  tables tables: table_store.Tables,
  grow grow: List(store.StackGrowth),
  made made: List(store.HeldItem),
  now_unix_ms now_unix_ms: Int,
  reason reason: Int,
) -> List(Frame) {
  list.append(
    list.map(grow, fn(growth) {
      count_changed_frame(
        guid: growth.item_guid,
        count: growth.new_count,
        reason:,
      )
    }),
    list.map(made, fn(stack) {
      held_item_frame(tables:, item: stack, now_unix_ms:, reason:)
    }),
  )
}

/// The 0xCA that gives a held item's charges their new count (`opcode.0xca`); the client
/// raises no event for it.
pub fn charges_changed_frame(guid guid: Int, charges charges: Int) -> Frame {
  let body =
    bit_stream.must(
      ItemChargesChanged(item_guid: guid, charges:),
      item_charges_changed.encode,
    )
  Frame(message_id: item_charges_changed.message_id, body:)
}

/// The 0x1A7 that gives a held item the fraction of its most durability it has left.
pub fn durability_changed_frame(
  guid guid: Int,
  fraction fraction: Float,
) -> Frame {
  let body =
    bit_stream.must(
      ItemDurabilityChanged(
        item_guid: guid,
        fraction: float32.to_bits(fraction),
      ),
      item_durability_changed.encode,
    )
  Frame(message_id: item_durability_changed.message_id, body:)
}

/// The 0x148 that takes a held item away.
pub fn item_removed_frame(guid guid: Int, reason reason: Int) -> Frame {
  let body =
    bit_stream.must(ItemRemoved(item_guid: guid, reason:), item_removed.encode)
  Frame(message_id: item_removed.message_id, body:)
}
