//// The rule of the client's unlock request for an item (0x0400): which entries a used item gives
//// the account and the frames that answer it. Not built yet: every request is judged invalid, no
//// set gives an entry and the frames are empty.

import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/table/generic_unlock_set.{type GenericUnlockSet}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type HeldItem}
import gleam/dict
import gleam/list

/// The result 0 of 0x0985: the account holds every entry of the item's set.
pub const result_already_acquired = 0

/// The result 1 of 0x0985: the entries were given.
pub const result_granted = 1

/// The result 2 of 0x0985: the item has no set, or the place holds no item.
pub const result_invalid = 2

/// What the rule makes of a request.
pub type Decision {
  /// The place is one the client's own lookup never finds an item at, so the client does not send
  /// it: the request ends with no effect.
  NotSent
  /// The place holds no item, or the item's set gives no entry: the result is `result_invalid`.
  Invalid
  /// The account holds every entry of the item's set: the result is `result_already_acquired`.
  AlreadyHeld
  /// The item gives these entries, none of them held yet.
  Grants(item: HeldItem, entries: List(Int))
}

/// The tables' load fails unless every set holds one account-scope entry.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(
    key: table_store.DerivedKey("GenericUnlockSets"),
    build: fn(_) { Ok(dict.new()) },
  )
}

/// The non-zero entry ids of a set row, in column order.
pub fn entries_of(set _set: GenericUnlockSet) -> List(Int) {
  []
}

/// What the request for the item at `place` is, judged against the items held and the entries the
/// account holds.
pub fn decide(
  tables _tables: table_store.Tables,
  items _items: List(HeldItem),
  held _held: List(Int),
  place _place: ItemPlace,
) -> Decision {
  Invalid
}

/// The frames of a granted unlock: one 0x0982 for each entry, then 0x0985 with the result 1.
pub fn granted_frames(entries _entries: List(Int)) -> List(Frame) {
  []
}

/// The frame of a 0x0985 with the result.
pub fn result_frame(result result: Int) -> Frame {
  frame.Frame(message_id: result, body: <<>>)
}

/// The frame of the 0x0981 that lists the entries the account holds.
pub fn list_frame(entries entries: List(Int)) -> Frame {
  frame.Frame(message_id: list.length(entries), body: <<>>)
}
