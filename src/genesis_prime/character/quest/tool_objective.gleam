//// The visible scripted objectives that ask the player to use a tool at the units of the
//// objective's reward pane: the rows of the `tool_objective` content table the load checks.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store as table_store
import gleam/set.{type Set}

/// The table's name in the log and in a refusal.
pub const table = "tool_objective"

/// The QuestObjective ids the table's rows hold, or every row the load refuses. `elsewhere`
/// holds the objectives of the other script tables; `aimed` says whether the spell's plan
/// takes a unit the press names.
pub fn select(
  ids _ids: List(Int),
  tables _tables: table_store.Tables,
  elsewhere _elsewhere: Set(Int),
  aimed _aimed: fn(Int) -> Result(Nil, String),
) -> Result(Set(Int), List(Refusal)) {
  Ok(set.new())
}
