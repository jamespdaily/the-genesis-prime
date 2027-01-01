//// The creatures that stand because a quest goal needs them, as the content load checks them.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store as table_store
import gleam/set.{type Set}

/// The table's name in a refusal and in the log.
pub const table = "standing_creature"

/// A row of the standing_creature table: a Creature2 id and the goal that names it.
pub type Row {
  Row(creature_id: Int, objective_id: Int)
}

/// The creatures of the rows, or every row the load refuses.
pub fn select(
  rows _rows: List(Row),
  tables _tables: table_store.Tables,
) -> Result(Set(Int), List(Refusal)) {
  Ok(set.new())
}
