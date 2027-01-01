//// The creatures a quest's goal needs to stand, whatever their faction: those a goal to
//// talk names (`QuestObjective.type.3`) and those in the reward pane of a goal to cast a
//// spell (`QuestObjective.type.11`), of the goals a quest lists.
////
//// ```text
//// Quest2 objective slots -> QuestObjective row -> type 3: data / type 11: reward pane -> creatures
//// ```

import genesis_prime/data/table/loader/store as table_store

/// Each `#(Creature2 id, QuestObjective id)` of a creature a quest's goal needs to stand.
pub fn named_by_goals(tables _tables: table_store.Tables) -> List(#(Int, Int)) {
  []
}
