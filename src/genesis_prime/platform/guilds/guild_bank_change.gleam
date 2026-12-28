//// What an item move on a guild's bank writes, or why it is refused, and what the move tells
//// the asker's bag and the tabs' readers. `guild_change.decide` runs it on the facts the store
//// reads under the guild's row lock.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/store/store.{
  type BagChange, type BankItemLimits, type BankItemMove, type BankNews,
  type BankPlace, type HeldItem,
}
import gleam/option.{type Option}

/// The bytes one tab's rights take in a rank's word (`0x140699e60`).
pub type Write {
  /// `count` of the bag stack `bag` goes into the bank.
  PutIn(bag: HeldItem, count: Int, into: Into)
  /// `count` of the bank stack `bank` goes into the bag slot `bag_index`, on the stack `onto`.
  TakeOut(bank: HeldItem, count: Int, bag_index: Int, onto: Option(HeldItem))
  /// `count` of the bank stack `bank` goes to another slot of the bank.
  Within(bank: HeldItem, count: Int, into: Into)
}

/// What the bank slot a move aims at holds.
pub type Into {
  Free(place: BankPlace)
  /// The same item with room, which takes the count.
  Joins(stack: HeldItem)
  /// Another item, which takes the moved one's slot.
  Swaps(other: HeldItem)
}

/// What a write makes of the asker's bag and of the bank.
pub type Effects {
  Effects(bag: List(BagChange), bank: List(BankNews))
}

/// The bank slot a message's location and slot name, among the tabs `tabs` the guild has, each
/// of `slots` slots.
pub fn place(
  location location: Int,
  slot slot: Int,
  tabs tabs: List(Int),
  slots slots: Int,
) -> Result(BankPlace, GuildResult) {
  let _ = #(location, slot, tabs, slots)
  Error(guild_result.UnableToProcess)
}

/// What the move writes, else the result its asker is told. `rights` is the asker's rank's
/// word, `tabs` the tabs the guild has, `taken` the withdrawals of the asker from each tab
/// today and `items` what the tabs the move names hold.
pub fn decide(
  rights rights: Int,
  tabs tabs: List(Int),
  taken taken: List(Int),
  items items: List(HeldItem),
  move move: BankItemMove,
  limits limits: BankItemLimits,
) -> Result(Write, GuildResult) {
  let _ = #(rights, tabs, taken, items, move, limits)
  Error(guild_result.UnableToProcess)
}

/// What the write changes. `new_guid` is the guid of the part of a stack it makes, when it
/// makes one.
pub fn effects(write write: Write, new_guid new_guid: Int) -> Effects {
  let _ = #(write, new_guid)
  Effects(bag: [], bank: [])
}

/// The letters a disband's mail is: the items ten to a letter, the money with the first.
pub fn letters(
  items items: List(HeldItem),
  money money: Int,
) -> List(#(Int, List(HeldItem))) {
  let _ = #(items, money)
  []
}
