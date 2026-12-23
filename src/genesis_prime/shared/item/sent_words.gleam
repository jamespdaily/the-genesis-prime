//// The two words an item a character holds is sent with: the random-stat word and the rune
//// slot word.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store

pub type SentWords {
  SentWords(random_stats: Int, rune_slots: Int)
}

/// The words the held item `item_guid` of the Item2 `item2_id` is sent with, its stored
/// random-stat word being `random_stats`.
pub fn of(
  tables _tables: table_store.Tables,
  item2_id _item2_id: Item2Id,
  item_guid _item_guid: Int,
  random_stats random_stats: Int,
) -> SentWords {
  SentWords(random_stats:, rune_slots: 0)
}
