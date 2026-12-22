//// A character's path mission progress.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store.{type HeldPathMission}
import gleam/set.{type Set}

/// The character's path mission rows, the episodes its client holds and the kills and uses not
/// yet counted.
pub type Book {
  Book(rows: List(HeldPathMission), held: Set(Int), owed: List(Subject))
}

/// A kill or a use that may count.
pub type Subject {
  Killed(unit: target_group.Unit)
  Used(unit: target_group.Unit, checklist_index: Int)
}

/// The rows the subjects change, by mission id, and how many of them they complete.
pub type Advanced {
  Advanced(changes: List(HeldPathMission), completed: Int)
}

pub fn advance(
  tables _tables: table_store.Tables,
  path _path: Int,
  faction _faction: Int,
  book _book: Book,
  beaconed _beaconed: Set(Int),
  subjects _subjects: List(Subject),
) -> Advanced {
  Advanced(changes: [], completed: 0)
}

pub fn experience(tables _tables: table_store.Tables) -> Int {
  0
}

pub fn requirements() -> List(table_store.Requirement) {
  []
}

/// The name of the save of the rows, for the log.
pub fn save_named(missions _missions: List(HeldPathMission)) -> String {
  "the save of path mission progress"
}
