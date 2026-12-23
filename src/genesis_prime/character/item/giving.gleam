//// Whether the client lets a player give a held item to another holder (`CanGiveItemTo`,
//// 0x14056a2b0): the one test of the realm bank and of a trade's offer. In the client's order:
//// nothing without the Trading reward property, no worn bag and no item whose own flags hold
//// bit 7; a holder of the same account takes an item bound to the account; of the rest none
//// that is soulbound, and no crafting material without TradeskillMatTrading. The client's
//// further exception, a soulbound item whose trade time still runs, is never met: the server
//// writes no item with such a time.

import genesis_prime/character/item/supply_satchel
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/reward_property.{type ItemAllowances}
import gleam/int
import gleam/result

/// Bit 0 of an item's own flags: soulbound.
const soulbound = 1

/// Bit 6 of an item's own flags: bound to the account.
const bound_to_account = 64

/// Bit 7 of an item's own flags, which `CanGiveItemTo` refuses.
const never_given = 128

/// Whether the item of the row `item2_id` with the flags `item_flags` of its own may be given.
/// `worn_bag` is a bag worn in a bag slot, and `same_account` a holder of the player's own
/// account. The error is an item with no row in the tables.
pub fn may_give(
  tables tables: table_store.Tables,
  allowed allowed: ItemAllowances,
  item2_id item2_id: Item2Id,
  item_flags item_flags: Int,
  worn_bag worn_bag: Bool,
  same_account same_account: Bool,
) -> Result(Bool, Nil) {
  use bound_by_row <- result.try(
    item_property.is_always_soulbound(tables:, item2_id: item2_id.value)
    |> result.replace_error(Nil),
  )
  use account_bound <- result.map(
    item_property.is_account_bound(tables:, item2_id: item2_id.value)
    |> result.replace_error(Nil),
  )
  let holds = fn(bit) { int.bitwise_and(item_flags, bit) != 0 }
  let material = result.is_ok(supply_satchel.material_of(tables:, item2_id:))
  allowed.trading
  && !worn_bag
  && !holds(never_given)
  && {
    same_account
    && { account_bound || holds(bound_to_account) }
    || !bound_by_row
    && !holds(soulbound)
    && { allowed.material_trading || !material }
  }
}
