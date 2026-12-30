//// The exits of the start zones.

import genesis_prime/data/content/refusal.{type Refusal as LoadRefusal}
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store.{type Key} as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import gleam/option.{type Option}

/// The table's name in the log, in a refusal and of its term.
pub const table = "zone_exit"

/// One row of the zone_exit table as the load reads it.
pub type Row {
  Row(creature_id: Int, world_location2_id: Int, objective_id: Option(Int))
}

/// The exits of a load.
pub opaque type Exits {
  Exits
}

/// Why a creature does not take the player.
pub type Refusal {
  /// The creature is not an exit.
  NotAnExit
  /// The quest is held and the exit's objective is neither open nor done.
  StepsUndone(quest_id: Int)
}

/// The exits the rows make, or every row the load refuses.
pub fn select(
  rows _rows: List(Row),
  tables _tables: table_store.Tables,
) -> Result(Exits, List(LoadRefusal)) {
  Ok(Exits)
}

/// No exit.
pub fn none() -> Exits {
  Exits
}

/// Puts the exits under the key, once.
pub fn put(key key: Key, exits exits: Exits) -> Nil {
  table_store.put_content(key:, table:, id: 0, value: exits)
}

/// The landing of an exit for the player's log.
pub fn landing(
  tables _tables: table_store.Tables,
  quests _quests: QuestView,
  creature_id _creature_id: Creature2Id,
) -> Result(Place, Refusal) {
  Error(NotAnExit)
}
