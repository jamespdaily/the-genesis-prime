//// The variant of the benchmark that reads the tree built once at load and still walks every node:
//// it shows what the build once saves and what the walk still costs.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/shared/quest/periodic_offers
import gleam/dict
import gleam/result
import tools/periodic_walk

/// The quests the group of this quest offers at the reset time.
pub fn offered(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  reset_time reset_time: Int,
) -> List(Int) {
  case
    periodic_offers.group_of(groups: periodic_quest_group.all(tables), quest:)
  {
    Error(Nil) -> []
    Ok(group) -> offered_in(tables:, group: group.id, reset_time:)
  }
}

fn offered_in(
  tables tables: table_store.Tables,
  group group: Int,
  reset_time reset_time: Int,
) -> List(Int) {
  periodic_walk.roll(tree: periodic_offers.tree(tables:), reset_time:).quests
  |> dict.get(group)
  |> result.unwrap([])
}
