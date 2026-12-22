//// The two banks: the character's own (location 2) and the realm bank the characters of an
//// account share (location 10). The client opens a bank window itself after its 0x7ea of
//// kind 66 or 67 (genesis_prime/character/interaction), and an item moves into or out of a
//// bank only while its window is open (genesis_prime/character/item/inventory).

import genesis_prime/character/item/supply_satchel
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/reward_property.{type ItemAllowances}
import gleam/int
import gleam/result

/// Bit 0 of an item's own flags: soulbound.
const soulbound = 1

/// Bit 6 of an item's own flags: bound to the account.
const bound_to_account = 64

/// Bit 7 of an item's own flags, which the client's `CanGiveItemTo` refuses.
const never_given = 128

/// The bank whose window the player has open and whose banker is in reach.
pub type Kind {
  /// The character's own bank.
  CharacterBank
  /// The account's shared realm bank.
  RealmBank
}

/// The location of the character's own bank.
pub const bank_location = 2

/// The location of the realm bank (`player.realm_bank_capacity`).
pub const realm_bank_location = 10

/// The account entitlement without which the realm bank has no slot,
/// SharedRealmBankUnlock (`player.realm_bank_capacity`).
pub const realm_bank_unlock_entitlement_id = 74

/// The slots of the realm bank of an account that holds the unlock and no
/// SharedRealmBankSlots entitlement (`player.realm_bank_capacity`).
pub const realm_bank_usable_slots = 20

/// Whether the realm bank takes the item, as the client's `CanGiveItemTo` (0x14056a2b0) has it
/// for the same account: nothing without the Trading reward property, no bag worn in a bag
/// slot (`worn_bag`) and no item whose own flags hold bit 7; then every account-bound item, and of the others none that is
/// soulbound, nor a crafting material without TradeskillMatTrading. The error is an item with
/// no row in the tables.
pub fn realm_takes(
  tables tables: table_store.Tables,
  allowed allowed: ItemAllowances,
  item item: HeldItem,
  worn_bag worn_bag: Bool,
) -> Result(Bool, Nil) {
  use account_bound <- result.map(
    item_property.is_account_bound(tables:, item2_id: item.item2_id.value)
    |> result.replace_error(Nil),
  )
  let holds = fn(bit) { int.bitwise_and(item.words.item_flags, bit) != 0 }
  let material =
    result.is_ok(supply_satchel.material_of(tables:, item2_id: item.item2_id))
  case allowed.trading && !worn_bag && !holds(never_given) {
    False -> False
    True ->
      account_bound
      || holds(bound_to_account)
      || !holds(soulbound)
      && { allowed.material_trading || !material }
  }
}
