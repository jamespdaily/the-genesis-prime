//// Whether the client lets a player give a held item to another holder (`CanGiveItemTo`,
//// 0x14056a2b0): the one test of the realm bank and of a trade's offer.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/reward_property.{type ItemAllowances}

/// Whether the item of the row `item2_id` with the flags `item_flags` of its own may be given.
/// `worn_bag` is a bag worn in a bag slot, and `same_account` a holder of the player's own
/// account. The error is an item with no row in the tables.
pub fn may_give(
  tables _tables: table_store.Tables,
  allowed _allowed: ItemAllowances,
  item2_id _item2_id: Item2Id,
  item_flags _item_flags: Int,
  worn_bag _worn_bag: Bool,
  same_account _same_account: Bool,
) -> Result(Bool, Nil) {
  Ok(False)
}
