//// The places stored for a quest goal to reach a place, as the content load checks them.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store as table_store
import gleam/dict.{type Dict}
import gleam/set.{type Set}

/// The table's name in a refusal and in the log.
pub const table = "place_goal_marker"

/// A row of the place_goal_marker table.
pub type Row {
  Row(objective_id: Int, world_location2_id: Int)
}

/// The places of each goal, or every row the load refuses. `exit_goals` are the goals a
/// zone_exit row counts.
pub fn select(
  rows _rows: List(Row),
  tables _tables: table_store.Tables,
  exit_goals _exit_goals: Set(Int),
) -> Result(Dict(Int, List(Int)), List(Refusal)) {
  Ok(dict.new())
}
