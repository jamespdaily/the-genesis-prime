//// What the client shows a rune slot request costs, in credits.

import genesis_prime/data/table/loader/store as table_store

/// The costs of an item's rune slots: add one, recover a rune, reroll a slot.
pub type Costs {
  Costs(add: Int, recover: Int, reroll: Int)
}

/// The costs for an item of the ItemQuality `quality` at the power level `level`.
pub fn of(
  tables _tables: table_store.Tables,
  quality _quality: Int,
  level _level: Int,
) -> Costs {
  Costs(add: 0, recover: 0, reroll: 0)
}
