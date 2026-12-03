//// The collect objectives of the client's quests, by where their item comes from.

import genesis_prime/data/table/loader/store
import genesis_prime/shared/quest/quest_row

/// Where the item of a collect objective comes from.
pub type Class {
  Linked
  Pane
  NoItemRow
  Harvest
  Salvage
  QuestReward
  RetailRecord
  Marked
  NoSource
}

/// What the measure found: the objective ids of each class.
pub type Report {
  Report(classes: List(#(Class, List(Int))))
}

/// The class of the objective at `index` of the quest.
pub fn class_of(
  tables _tables: store.Tables,
  quest_id _quest_id: Int,
  index _index: Int,
  objective _objective: quest_row.Objective,
) -> Class {
  NoSource
}

/// The measure over the loaded tables.
pub fn measure(tables _tables: store.Tables) -> Report {
  Report(classes: [])
}

/// The measure as the coverage output prints it.
pub fn render(report _report: Report) -> String {
  ""
}

/// How many objectives are of this class.
pub fn count(report _report: Report, class _class: Class) -> Int {
  0
}

/// The plain name of a class, as the measure prints it.
pub fn label(class _class: Class) -> String {
  ""
}

/// The objective ids of this class.
pub fn ids(report _report: Report, class _class: Class) -> List(Int) {
  []
}
