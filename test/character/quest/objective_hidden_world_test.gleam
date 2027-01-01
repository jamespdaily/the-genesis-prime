//// Which hidden goals no creature can count (`genesis_prime/character/quest/objective`
//// `uncountable_hidden`), over the content load of the client's whole tables and the world
//// database's spawns: the list a new client row or spawn row changes.
////
//// - quest 5633 (Into the Wild) slot 1 is QuestObjective 8565 (type 5, flags 8, no marker),
////   linked by Creature2 24399 alone, of which the world database holds no spawn.
//// - The other 27 name nothing to count: hidden, required, no marker, no reward pane, no
////   creature link. A new row of the client that is one joins this list by a decision.

import genesis_prime/character/quest/objective
import genesis_prime/root/content/objective_set
import gleam/set
import support/whole_data
import support/world_content_support
import tools/owned_test
import unitest

pub fn the_hidden_goals_nothing_can_count_are_these_28_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.world_content()])
  let key = world_content_support.world_content().key
  assert objective_set.read(key:, table: objective.uncountable_hidden_table)
    == set.from_list([
      // 5633's linked goal.
      8565,
      // Type 10 with data 0.
      7805,
      10_516,
      11_509,
      13_432,
      14_169,
      14_170,
      14_311,
      19_035,
      // Type 14 with data 0.
      15_778,
      16_571,
      16_572,
      17_804,
      // Type 32 with no reward pane.
      13_426,
      13_839,
      13_840,
      13_841,
      13_842,
      14_698,
      16_145,
      16_147,
      16_508,
      16_574,
      18_061,
      18_062,
      18_168,
      18_170,
      19_001,
    ])
    as "the load stores these and no other"
}
