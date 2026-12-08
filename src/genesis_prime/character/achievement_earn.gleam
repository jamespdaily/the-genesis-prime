//// A stub: the rule that ticks the type 6 achievements a completed quest names replaces its
//// bodies.

import genesis_prime/character/quest/quest
import genesis_prime/data/table/achievement_checklist.{type AchievementChecklist}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store

/// One slot of a type 6 achievement's checklist that a quest fills: the achievement, its bit in
/// word A and the prerequisite of the checklist row.
pub type Slot {
  Slot(achievement_id: Int, bit: Int, prerequisite_id: Int)
}

/// A row the gate could not read, so it ticked nothing: a prerequisite whose row is missing or
/// whose condition the server cannot read, which is not the same as a prerequisite not met.
pub type Unread {
  Unread(
    achievement_id: Int,
    prerequisite_id: Int,
    failure: quest.PrerequisiteFailure,
  )
}

/// What a completed quest earns: the entries to save with their whole new words, in ascending
/// achievement id, and the rows the gate could not read.
pub type Earned {
  Earned(changes: List(store.HeldAchievement), unread: List(Unread))
}

/// The slot a checklist row is.
pub fn slot_of(row: AchievementChecklist) -> Slot {
  Slot(
    achievement_id: row.achievement_id,
    bit: row.bit,
    prerequisite_id: row.prerequisite_id,
  )
}

/// The slots that name a quest.
pub fn slots_of(
  tables _tables: table_store.Tables,
  quest_id _quest_id: Int,
) -> List(Slot) {
  []
}

/// The quests that name a slot of a type 6 achievement, in ascending order.
pub fn indexed_quests(tables _tables: table_store.Tables) -> List(Int) {
  []
}

/// How many slots an achievement needs to complete.
pub fn needed(
  tables _tables: table_store.Tables,
  achievement_id _achievement_id: Int,
) -> Int {
  0
}

/// What the completion of a quest earns a character that holds these entries.
pub fn earned(
  tables _tables: table_store.Tables,
  held _held: List(store.HeldAchievement),
  quest_id _quest_id: Int,
  asker _asker: quest.Asker,
  now_unix_ms _now_unix_ms: Int,
) -> Earned {
  Earned(changes: [], unread: [])
}
