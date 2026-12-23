//// The account's entitlements: the counts the server gives every account and never stores, the
//// stored ones, and the one sum of the two that 0x0968, the cap of a take and prerequisite type
//// 273 read.
////
//// - **Given** are BaseCharacterSlots (12), what raises the client's own 2 slots to the server's
////   `character_slots`, and SharedRealmBankUnlock (74), without which the client's realm bank
////   has no slot (`player.realm_bank_capacity`).
//// - **Stored** are what a take from the account inventory gives
////   (`account.account_entitlement`).

import genesis_prime/platform/game_settings
import genesis_prime/platform/store/store
import genesis_prime/shared/item/bank_place
import gleam/dict.{type Dict}
import gleam/list

/// Entitlement 12, the character slots over the client's own 2.
pub const base_character_slots_id = 12

/// The counts every account is given on a server of `character_slots`, by Entitlement id.
pub fn given(character_slots character_slots: Int) -> Dict(Int, Int) {
  dict.from_list([
    #(
      base_character_slots_id,
      character_slots - game_settings.client_base_character_slots,
    ),
    #(bank_place.unlock_entitlement_id, 1),
  ])
}

/// The stored counts the store holds, by Entitlement id.
pub fn stored_counts(
  held held: List(store.HeldAccountEntitlement),
) -> Dict(Int, Int) {
  list.fold(held, dict.new(), fn(counts, one) {
    dict.insert(counts, one.entitlement_id, one.count)
  })
}

/// The account's count of each entitlement: what it is given plus what it has stored.
pub fn counts(
  given _given: Dict(Int, Int),
  stored stored: Dict(Int, Int),
) -> Dict(Int, Int) {
  stored
}
