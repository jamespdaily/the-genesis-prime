//// What a quest owes the player when it is accepted: the items its Quest2 row pushes.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/platform/store/store.{type HeldItem, type HeldMaterial}

/// What a quest's accept owes the player.
pub type Owed {
  /// Nothing: the quest pushes no item, or the player holds what it pushes.
  Nothing
  /// `count` of the item `item2_id`.
  Item(item2_id: Item2Id, count: Int)
  /// The quest pushes an item the tables give the server no way to make.
  NoItem(item2_id: Item2Id)
}

/// What accepting the quest owes a player who holds `items` and `materials`.
pub fn owed(
  quest _quest: Quest2,
  tables _tables: table_store.Tables,
  items _items: List(HeldItem),
  materials _materials: List(HeldMaterial),
) -> Owed {
  Nothing
}
