//// The places of the bank and of the account's realm bank in the character's items, which
//// hold the bags and both banks alike, and the entitlement the realm bank needs.

import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/platform/store/store
import gleam/int

/// The location of the worn items and the bags.
pub const worn_location = 0

/// The location of the bags' items.
pub const inventory_location = store.inventory_location

/// The location of the character's own bank.
pub const bank_location = 2

/// The location of the realm bank (`player.realm_bank_capacity`).
pub const realm_bank_location = store.realm_bank_location

/// The equipped slots of the bags that widen the bank (`0x1403b11b0`).
pub const first_bank_bag_slot = 21

const last_bank_bag_slot = 30

/// The account entitlement without which the realm bank has no slot,
/// SharedRealmBankUnlock (`player.realm_bank_capacity`).
pub const unlock_entitlement_id = 74

/// The account entitlement each of which adds 10 realm bank slots, SharedRealmBankSlots
/// (`player.realm_bank_capacity`).
pub const realm_bank_slots_entitlement_id = 75

/// The usable slots of the realm bank of an account that holds the unlock and `extra`
/// SharedRealmBankSlots (`player.realm_bank_capacity`).
pub fn realm_bank_slots(extra extra: Int) -> Int {
  int.min(20 + 10 * extra, 250)
}

/// Whether the equipped index is one of the bank bags' slots.
pub fn in_bank_bag_slots(bag_index: Int) -> Bool {
  bag_index >= first_bank_bag_slot && bag_index <= last_bank_bag_slot
}

/// Whether the place is a bank's: in the bank, in the realm bank, or a bank bag's slot.
pub fn in_a_bank(place place: ItemPlace) -> Bool {
  place.location == bank_location
  || place.location == realm_bank_location
  || { place.location == worn_location && in_bank_bag_slots(place.bag_index) }
}
