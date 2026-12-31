//// Which hidden goals no creature can count (`genesis_prime/character/quest/objective`
//// `uncountable_hidden`), over the content load of the client's whole tables and the world
//// database's spawns: the list a new client row or spawn row changes.
////
//// - quest 5633 (Into the Wild) slot 1 is QuestObjective 8565 (type 5, flags 8, no marker),
////   linked by Creature2 24399 alone, of which the world database holds no spawn.

import genesis_prime/root/content/spawn as content_spawn
import gleam/set
import support/whole_data
import support/world_content_support
import tools/owned_test
import unitest

pub fn quest_5633_is_the_only_hidden_goal_no_creature_can_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.world_content()])
  let key = world_content_support.world_content().key
  assert content_spawn.uncountable_hidden_objectives(key:)
    == set.from_list([8565])
    as "the load stores QuestObjective 8565 and no other"
}
