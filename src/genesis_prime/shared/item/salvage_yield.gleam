//// What a salvage of gear gives.

import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_drop.{type Drop}

/// The results a salvage of the item of `row` draws from, with their weights.
pub fn drops(
  tables _tables: table_store.Tables,
  row _row: item2.Item2,
) -> Result(List(Drop), Nil) {
  Error(Nil)
}
