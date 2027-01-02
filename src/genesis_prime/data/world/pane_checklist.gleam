//// The units of a checklist objective's reward pane that the objective counts beside those
//// of its own TargetGroup. This stub adds none.

import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import gleam/dict.{type Dict}
import gleam/result

const key: table_store.DerivedKey(Dict(Int, List(Creature2Id))) =
  table_store.DerivedKey("PaneChecklists")

/// The (quest id, objective index) pairs the creature's columns name.
pub fn names(
  tables _tables: table_store.Tables,
  row _row: Creature2,
) -> List(#(Int, Int)) {
  []
}

/// The units each checklist objective's reward pane adds.
pub fn derivation(
  objective_ids _objective_ids: fn(Quest2) -> List(Int),
) -> table_store.Derivation {
  table_store.derivation(key:, build: fn(_tables) { Ok(dict.new()) })
}

/// The creatures the objective's reward pane adds.
pub fn added(
  tables tables: table_store.Tables,
  objective_id objective_id: Int,
) -> List(Creature2Id) {
  dict.get(table_store.derived(tables:, key:), objective_id)
  |> result.unwrap([])
}
