//// Where the item of a collect objective (quest objective type 4) comes from.

import genesis_prime/data/gap
import genesis_prime/data/table/id.{type Creature2Id, type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/quest/objective_event.{type Event}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}

/// What gives a collect objective its item.
pub type Source {
  Linked(creatures: List(Creature2Id))
  Pane(group: Int)
  NoCreature
}

/// The source of the objective at `index` of the quest.
pub fn source_of(
  tables _tables: table_store.Tables,
  quest_id _quest_id: Int,
  index _index: Int,
  objective _objective: quest_row.Objective,
) -> Source {
  NoCreature
}

/// The items one event owes the player.
pub fn owed(
  view _view: QuestView,
  tables _tables: table_store.Tables,
  items _items: List(HeldItem),
  event _event: Event,
) -> List(Item2Id) {
  []
}

/// Whether an open collect objective still needs this item.
pub fn short(
  view _view: QuestView,
  tables _tables: table_store.Tables,
  items _items: List(HeldItem),
  item _item: Item2Id,
) -> Bool {
  False
}

/// Whether the unit is one a use of gives an open collect objective its item.
pub fn offered_use(
  view _view: QuestView,
  tables _tables: table_store.Tables,
  unit _unit: target_group.Unit,
) -> Bool {
  False
}

/// The rows the load needs.
pub fn requirements() -> List(table_store.Requirement) {
  []
}

/// What a collect objective does not get from the server.
pub fn gaps() -> List(gap.Entry) {
  []
}
