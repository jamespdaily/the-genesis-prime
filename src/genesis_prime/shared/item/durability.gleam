//// The durability of gear: the most an item holds, what a death leaves of it and what the
//// client is told.

import genesis_prime/data/table/loader/store as table_store

/// The most durability of the Item2 `item2_id`.
pub fn most(
  tables _tables: table_store.Tables,
  item2_id _item2_id: Int,
) -> Int {
  0
}

/// The fraction of its most durability an item that has lost `lost` points has left.
pub fn fraction(most _most: Int, lost _lost: Int) -> Float {
  1.0
}

/// The points an item has lost after a death that takes `percent` of its most.
pub fn after_death(
  most _most: Int,
  lost lost: Int,
  percent _percent: Int,
) -> Int {
  lost
}
