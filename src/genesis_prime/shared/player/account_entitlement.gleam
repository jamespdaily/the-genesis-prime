//// The account's entitlements: the counts the server gives every account and never stores, the
//// stored ones, and the one sum of the two that 0x0968, the cap of a take and prerequisite type
//// 273 read.
////
//// - **Given** are BaseCharacterSlots (12), what raises the client's own 2 slots to the server's
////   `character_slots`, and SharedRealmBankUnlock (74), without which the client's realm bank
////   has no slot (`player.realm_bank_capacity`).
//// - **Stored** are what a take from the account inventory gives
////   (`account.account_entitlement`).

import genesis_prime/data/message/account_entitlements.{AccountEntitlements}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/held_entitlement.{HeldEntitlement}
import genesis_prime/platform/game_settings
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/bank_place
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result

/// Entitlement 12, the character slots over the client's own 2.
pub const base_character_slots_id = 12

/// Entitlement 49, while the account holds which it takes no Fortune Coins
/// (`0x1404e34b0`, `AccountItemLib`'s canClaim).
pub const no_fortune_coins_id = 49

/// Entitlement 15, `EconomyParticipation`: without it the client starts no trade
/// (`trading.lua:350`).
pub const economy_participation_id = 15

/// The counts every account is given on a server of `character_slots`, by Entitlement id.
pub fn given(character_slots character_slots: Int) -> Dict(Int, Int) {
  dict.from_list([
    #(
      base_character_slots_id,
      character_slots - game_settings.client_base_character_slots,
    ),
    #(bank_place.unlock_entitlement_id, 1),
    #(economy_participation_id, 1),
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

/// The 0x0968 that sets the count of each entitlement of `counts`, in ascending id. The client
/// sets only the entries the list holds (`opcode.0x968`).
pub fn list_frame(counts counts: Dict(Int, Int)) -> Frame {
  let entitlements =
    dict.to_list(counts)
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    |> list.map(fn(one) { HeldEntitlement(entitlement_id: one.0, count: one.1) })
  Frame(
    message_id: account_entitlements.message_id,
    body: bit_stream.must(
      AccountEntitlements(entitlements:),
      account_entitlements.encode,
    ),
  )
}

/// The account's count of each entitlement: what it is given plus what it has stored.
pub fn counts(
  given given: Dict(Int, Int),
  stored stored: Dict(Int, Int),
) -> Dict(Int, Int) {
  dict.combine(given, stored, int.add)
}

/// The count of one entitlement in `counts` or a part of it, 0 when it holds none.
pub fn count(counts counts: Dict(Int, Int), id id: Int) -> Int {
  dict.get(counts, id) |> result.unwrap(0)
}
