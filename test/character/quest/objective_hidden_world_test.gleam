//// Which hidden goals no creature can count (`genesis_prime/character/quest/objective`
//// `uncountable_hidden`), over the content load of the client's whole tables and the world
//// database's spawns: the list a new client row or spawn row changes.
////
//// - quest 5633 (Into the Wild) slot 1 is QuestObjective 8565 (type 5, flags 8, no marker),
////   linked by Creature2 24399 alone, of which the world database holds no spawn.
//// - quest 7759 (Tresayne's Late Arrival) slot 2 is 18011 (type 14, hidden): it counts with the
////   last shard of slot 1, a touch goal.
//// - The other 25 name nothing to count: hidden, required, no marker, no reward pane, no
////   creature link. A new row of the client that is one joins this list by a decision.
//// - Two goals that look alike are linked, so they are not of the list: 11509 (quest 6794, by
////   Creature2 31416, 31557 and 31558) and 19035 (quest 9958, by Creature2 70247 to 70249
////   through Prerequisite 37306).

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/root/content/objective_set
import genesis_prime/shared/quest/objective_action
import genesis_prime/shared/quest/objective_link
import gleam/list
import gleam/set
import support/client_tables
import support/whole_data
import support/world_content_support
import tools/owned_test
import unitest

pub fn the_hidden_goals_nothing_can_count_are_these_27_test() -> Nil {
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
      13_432,
      14_169,
      14_170,
      14_311,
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
      // Behind a touch goal (`objective.follows_a_touch`): quest 7759's three capacitors.
      18_011,
    ])
    as "the load stores these and no other"
}

pub fn no_spell_or_item_advances_a_hidden_goal_nothing_can_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let goals = {
    use quest <- list.flat_map(quest_log.quests(tables:))
    list.index_map(quest.objectives, fn(goal, index) { #(index, goal) })
    |> list.filter(fn(slot) {
      objective.names_nothing_to_count(
        tables:,
        quest_id: quest.id,
        index: slot.0,
        objective: slot.1,
      )
    })
    |> list.map(fn(slot) { #(quest.id, slot.0) })
  }
  assert list.length(goals) == 25
  assert list.filter(goals, fn(goal) {
      objective_action.by_effect(tables:, quest_id: goal.0, index: goal.1)
      || objective_action.by_item(tables:, quest_id: goal.0, index: goal.1)
    })
    == []
  assert objective_link.creatures_linked(tables:, quest_id: 7148, index: 1)
    == []
    as "no creature's use is a goal of 7148, so its kill alone leads to Achieved"
}
