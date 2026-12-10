//// The items that start a quest (Item2 `quest2IdActivation`), and whether a player of a faction may be
//// given one: a stub.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import gleam/set.{type Set}

/// What else the client's `CanAcceptQuest` asks of the quest of an item, which depends on the
/// player's state and is not judged.
pub type Condition {
  Level
  PrerequisiteQuests
  Exclusions
  Periodic
  PrerequisiteId
}

pub fn derivation() -> table_store.Derivation {
  panic as "not built"
}

pub fn requirements() -> List(table_store.Requirement) {
  []
}

pub fn allows(
  tables _tables: table_store.Tables,
  faction _faction: Int,
  item _item: Item2Id,
) -> Bool {
  True
}

pub fn withheld_from(
  tables _tables: table_store.Tables,
  faction _faction: Int,
) -> Set(Int) {
  set.new()
}

pub fn conditions(
  tables _tables: table_store.Tables,
  item _item: Item2Id,
) -> List(Condition) {
  []
}
