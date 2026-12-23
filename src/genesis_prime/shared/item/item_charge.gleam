//// What a use of an item spends, as a pure rule on the held item, and the sequence of the
//// spend between the unit, the character and the store.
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

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch, HeldItem,
}
import genesis_prime/shared/item/item_frame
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
/// for `NothingToSpend`. `learn` are the recipes, `open_sets` the action sets and `unlock` the
/// account's GenericUnlockEntry ids the same transaction stores when the spend is made.
pub fn request(
  spend spend: Spend,
  item item: HeldItem,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
  learn learn: List(Int),
  open_sets open_sets: List(Int),
  unlock unlock: List(Int),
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
        learn:,
        open_sets:,
        unlock:,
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
          learn:,
          open_sets:,
          unlock:,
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
      Some(item_frame.count_changed_frame(
        guid: item.item_guid,
        count: stack_count,
        reason: item_frame.consume_charge,
      )),
    )
    ChargeLowered(charges:) -> #(
      replaced(HeldItem(..item, words: store.ItemWords(..item.words, charges:))),
      Some(item_frame.charges_changed_frame(guid: item.item_guid, charges:)),
    )
    Gone -> #(
      list.filter(items, fn(held) { held.item_guid != item.item_guid }),
      Some(item_frame.item_removed_frame(
        guid: item.item_guid,
        reason: item_frame.consume_charge,
      )),
    )
  }
}

/// The frames that tell the client an item as the character holds it (`held`) after the unit
/// showed it as `predicted` (the true frame of a `Correction`): 0x17f
/// and 0xca with the character's count and charges when both hold it; 0x148 when only the unit
/// holds it; 0x111 when only the character does; none when neither. The values are absolute, so
/// the frames are right whatever the client was last told. The reasons are the spend's own
/// (ConsumeCharge for the count and the removal, `opcode.0x17f`, `opcode.0x148`), and 0 for the
/// added item, as a split's (0 StackSplit, which raises no notice); the client reads
/// a reason only for the notice it raises, so a guess among these does not change the item.
pub fn trued(
  tables tables: table_store.Tables,
  predicted predicted: Option(HeldItem),
  held held: Option(HeldItem),
  now_unix_ms now_unix_ms: Int,
) -> List(Frame) {
  case predicted, held {
    Some(_), Some(item) -> [
      item_frame.count_changed_frame(
        guid: item.item_guid,
        count: item.stack_count,
        reason: item_frame.consume_charge,
      ),
      item_frame.charges_changed_frame(
        guid: item.item_guid,
        charges: item.words.charges,
      ),
    ]
    Some(gone), None -> [
      item_frame.item_removed_frame(
        guid: gone.item_guid,
        reason: item_frame.consume_charge,
      ),
    ]
    None, Some(item) -> [
      item_frame.held_item_frame(tables:, item:, now_unix_ms:, reason: 0),
    ]
    None, None -> []
  }
}
