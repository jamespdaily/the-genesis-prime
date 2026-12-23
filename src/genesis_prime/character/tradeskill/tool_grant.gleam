//// The gathering tool a talk owes: a gathering quest's talk objective names the person who
//// hands the tool out (content.harvest_tool_grant), who gives it while the quest is in the
//// log and the player holds no such item. Full bags give nothing; a later talk gives it.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{type Creature2Id, type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/quest/quest_view
import genesis_prime/shared/tradeskill/harvest_yield.{type Harvest}
import gleam/list

/// The tools a talk with a creature of `creature_id` owes the player.
pub fn owed(
  harvest harvest: Harvest,
  tables tables: table_store.Tables,
  view view: quest_view.QuestView,
  items items: List(HeldItem),
  creature_id creature_id: Creature2Id,
) -> List(Item2Id) {
  quest_view.active_ids(view:)
  |> list.flat_map(fn(quest_id) {
    quest_view.quest_of(tables:, quest_id:).objectives
  })
  |> list.filter_map(fn(objective) {
    case objective_kind.talked_creature(objective.kind) == Ok(creature_id) {
      True ->
        harvest_yield.tool_of(
          harvest:,
          quest_objective_id: objective.objective_id,
        )
      False -> Error(Nil)
    }
  })
  |> list.filter(fn(item2_id) { !held(items:, item2_id:) })
  |> list.unique
}

/// Whether the player holds an item of the Item2, in its bags or worn.
pub fn held(items items: List(HeldItem), item2_id item2_id: Item2Id) -> Bool {
  list.any(items, fn(item) { item.item2_id == item2_id })
}
