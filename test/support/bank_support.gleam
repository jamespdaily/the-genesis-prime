//// The allowances and places of the bank and realm bank tests.

import genesis_prime/shared/item/reward_property.{
  type ItemAllowances, ItemAllowances,
}

/// The allowances of the account the server sends: `bag_slots` bag slots, the two
/// bank bag slots of property 13 and the trading of property 14.
pub fn allowed(bag_slots bag_slots: Int) -> ItemAllowances {
  ItemAllowances(
    bag_slots:,
    bank_bag_slots: 2,
    trading: True,
    material_trading: False,
    realm_bank_slots: 20,
  )
}
