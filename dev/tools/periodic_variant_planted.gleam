//// The planted change of the benchmark: the path variant with its roll done twice, a known added
//// cost of one roll, so the harness shows it can see a change of that size.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import tools/periodic_variant_path

/// The quests the group of this quest offers at the reset time, found twice.
pub fn offered(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  reset_time reset_time: Int,
) -> List(Int) {
  let _first = periodic_variant_path.offered(tables:, quest:, reset_time:)
  periodic_variant_path.offered(tables:, quest:, reset_time:)
}
