//// What the walked quests' player wears: for each equipped slot, the best quest reward its
//// level, class, race and faction let it wear.

import genesis_prime/data/table/loader/store as table_store

/// An item worn at an equipped slot's bag index (location 0).
pub type Worn {
  Worn(bag_index: Int, item2_id: Int)
}

/// A quest reward that could be worn at a bag index, with its item's power level.
pub type Reward {
  Reward(bag_index: Int, item2_id: Int, power_level: Int)
}

/// The rewards a character of this class, race, faction and level wears.
pub fn chosen(
  tables _tables: table_store.Tables,
  class_id _class_id: Int,
  race_id _race_id: Int,
  faction_id _faction_id: Int,
  level _level: Int,
) -> List(Worn) {
  []
}

/// What is worn after the rewards are put over `worn`.
pub fn dressed(
  worn worn: List(Worn),
  rewards _rewards: List(Reward),
) -> List(Worn) {
  worn
}
