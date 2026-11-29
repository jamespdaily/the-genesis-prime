//// What a use of an item spends, as a pure rule on the held item, and the sequence of the
//// spend between the unit, the character and the store (the Design of #1483, 4.6, option C).
////
//// ```
//// 0x943 ─▶ unit: cast.use_item checks it once, at the press, against the unit's items
////    refused ─▶ written at once          Started(press, start) ─▶ spend(item, limits)
////    NothingToSpend ─▶ the cast starts at the press, nothing crosses
////    otherwise, at the press, in this order:
////      the unit lowers its copy (copies.predicted, ref r), writes the inventory frame, starts
////      the cast and writes its frames, and tells the character Spend(unit, r, guid, facts)
//// character ─ Spend ─▶ the held item under the guid, spend again, Ask(SpendItem | DeleteItem)
////    ItemsSaved   ─▶ its items lowered; spend_answered = r; Copy(Items, answered: r); the
////                    objectives the items open; the item expiry timer
////    refused, or the item no longer held ─▶ items as they are; the same copy; a log line
////    the store fails ─▶ the connection ends with reason 8; the charge stays; no copy
//// unit ─ Copy(Items, answered >= r) ─▶ the copy's items with each spend above `answered`
////    applied again on top; the item's true frame (`trued`) when that is not what it predicted
//// ```
////
//// - **The client never spends a charge** and never lowers a stack for a use: only 0x111
////   and 0xca write the charges, only 0x17f the count (`opcode.0x111.charges`,
////   `opcode.0xca`), so the server spends and tells.
//// - **A stack loses one from its count** and keeps its charges (every charged stackable
////   row has maxCharges 1; an item that stacks one high is a single item); **a single item
////   loses one charge**; at the last of either the item is removed with 0x148 reason 1,
////   because the client reads a count of 0 as 1.
//// - **A row with maxCharges 0 is not spent** (`item_property.max_charges`, which takes a
////   proxy row's from its source row, `Item2.maxCharges.proxy`).
//// - **The cast starts at the press, the charge is saved after it.** A killing blow after a
////   healing press meets the heal first, and a press after an item press is judged with the
////   item's cast started. A unit that dies, or a character that ends, before the answer leaves
////   the charge spent (the character already has the spend) or unspent (it never got it).
//// - **One use is uncharged** when the store refuses the write or the character no longer
////   holds the item (a stale session in a takeover, an expiry within one copy of the press);
////   its effects stand. A second press of the last charge before the answer is refused at
////   the press, because the unit's own items no longer hold it.

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/inventory
import genesis_prime/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch, HeldItem,
}
import gleam/list
import gleam/option.{type Option, None, Some}

/// What a use does to the item it spends.
pub type Spend {
  /// The item's row holds no charges, so the use takes nothing from it.
  NothingToSpend
  /// The stack has more than one: its count goes to `stack_count`, its charges stay.
  StackLowered(stack_count: Int)
  /// The single item has more than one charge: they go to `charges`, its count stays 1.
  ChargeLowered(charges: Int)
  /// The use takes the last of the stack or the last charge: the item is removed.
  Gone
}

/// A use whose cast waits for the store's answer to the spend: the press, the held item as
/// it was, what the use spends, and what the press's checks kept for the cast
/// (`cast_state.ActivationStart`). The checks are made once, at the press; the cast is made
/// at the answer by `cast.item_started`, so every time of it is the answer's.
pub type Spending {
  Spending(
    press: cast_state.ItemPress,
    item: HeldItem,
    spend: Spend,
    start: cast_state.ActivationStart,
  )
}

/// What one use of `item` spends. `stack_limit` is the row's Item2.maxStackCount when the
/// item stacks (`item_property.stack_limit`), `max_charges` the client's effective maxCharges
/// of the row (`item_property.max_charges`). An item that stacks more than one high loses one
/// from its count; any other loses one charge. The item holds at least one charge when
/// `max_charges` is above 0: the use check refuses it first (result 25).
pub fn spend(
  item item: HeldItem,
  stack_limit stack_limit: Option(Int),
  max_charges max_charges: Int,
) -> Spend {
  case max_charges > 0, stack_limit {
    False, _ -> NothingToSpend
    True, Some(limit) if limit > 1 ->
      case item.stack_count {
        count if count > 1 -> StackLowered(stack_count: count - 1)
        _ -> Gone
      }
    True, Some(_) | True, None ->
      case item.words.charges {
        charges if charges > 1 -> ChargeLowered(charges: charges - 1)
        _ -> Gone
      }
  }
}

/// The store's request for the spend, fenced by the login's epoch and holding the item as
/// it is: `SpendItem` for a lowered stack or charge count, `DeleteItem` for `Gone`, none
/// for `NothingToSpend`.
pub fn request(
  spend spend: Spend,
  item item: HeldItem,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> Option(store.Request) {
  let lowered = fn(stack_count, charges) {
    Some(
      store.Items(store.SpendItem(
        account_id:,
        character_id:,
        session_epoch:,
        item:,
        stack_count:,
        charges:,
      )),
    )
  }
  case spend {
    NothingToSpend -> None
    StackLowered(stack_count:) -> lowered(stack_count, item.words.charges)
    ChargeLowered(charges:) -> lowered(item.stack_count, charges)
    Gone ->
      Some(
        store.Items(store.DeleteItem(
          account_id:,
          character_id:,
          session_epoch:,
          item:,
        )),
      )
  }
}

/// The held items after a saved spend, and the frame that tells the client: 0x17f with
/// reason 1 for a lowered stack, 0xca for a lowered charge count, 0x148 with reason 1 for
/// `Gone`, none for `NothingToSpend`.
pub fn spent(
  items items: List(HeldItem),
  item item: HeldItem,
  spend spend: Spend,
) -> #(List(HeldItem), Option(Frame)) {
  let replaced = fn(changed) {
    list.map(items, fn(held) {
      case held.item_guid == item.item_guid {
        True -> changed
        False -> held
      }
    })
  }
  case spend {
    NothingToSpend -> #(items, None)
    StackLowered(stack_count:) -> #(
      replaced(HeldItem(..item, stack_count:)),
      Some(inventory.count_changed_frame(
        guid: item.item_guid,
        count: stack_count,
        reason: inventory.consume_charge,
      )),
    )
    ChargeLowered(charges:) -> #(
      replaced(HeldItem(..item, words: store.ItemWords(..item.words, charges:))),
      Some(inventory.charges_changed_frame(guid: item.item_guid, charges:)),
    )
    Gone -> #(
      list.filter(items, fn(held) { held.item_guid != item.item_guid }),
      Some(inventory.item_removed_frame(
        guid: item.item_guid,
        reason: inventory.consume_charge,
      )),
    )
  }
}

/// The frames that tell the client an item as the character holds it after the unit predicted
/// another (the true frame of a `Correction`, the Design of #1483, 4.6): none when they agree;
/// 0x17f for another count and 0xca for other charges of an item both hold; 0x148 when the item
/// is gone; 0x111 when the unit removed an item the character still holds. 0x17f, 0xca and 0x111
/// carry absolute values, so the frames are right whatever the client was last told.
pub fn trued(
  predicted _predicted: Option(HeldItem),
  held _held: Option(HeldItem),
  now_unix_ms _now_unix_ms: Int,
) -> List(Frame) {
  panic as "not built"
}
