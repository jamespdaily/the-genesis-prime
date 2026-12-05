//// The kill objectives of types 8 and 16 whose TargetGroup reaches a creature set (a group
//// of type 9), so the coverage measure can show which of them a creature of the
//// creature_set table serves and which no creature of the server's does.

import genesis_prime/data/table/loader/store
import genesis_prime/shared/creature/creature_set.{type Sets}

/// A kill objective that reaches a creature set: its QuestObjective id and type, the quests
/// that hold it, the set values its data group and reward pane hold, and the creatures of
/// the table whose kill counts for it (none when it is unreached).
pub type Entry {
  Entry(
    objective: Int,
    type_number: Int,
    quests: List(Int),
    words: List(Int),
    served_by: List(Int),
  )
}

/// The objectives of types 8 and 16 that reach a creature set, each with the creatures of
/// `sets` whose kill counts for it.
pub fn find(tables _tables: store.Tables, sets _sets: Sets) -> List(Entry) {
  []
}

/// Whether a creature of the table counts for the objective.
pub fn is_served(entry entry: Entry) -> Bool {
  entry.served_by != []
}

/// The line that counts the objectives, those served and those unreached.
pub fn count_line(entries _entries: List(Entry)) -> String {
  ""
}

/// The list the coverage measure prints: each objective, served with its creatures or
/// unreached with its reason.
pub fn report(entries _entries: List(Entry)) -> String {
  ""
}
