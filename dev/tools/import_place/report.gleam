//// The report of one place: every row taken, guessed, moved or left out.

import tools/import_place/grade
import tools/import_place/plan.{type Plan}

/// What stands round the plan in the report.
pub type Context {
  Context(
    name: String,
    world_id: Int,
    commit: String,
    /// Names of Creature2 rows the plan may name.
    creature_name: fn(Int) -> String,
    /// The lines of the walk over the client's floors.
    walk: List(String),
  )
}

/// The `spawns` section: its count line and a line for every guess, move and row
/// left out.
pub fn spawns(graded _graded: grade.Graded) -> List(String) {
  todo
}

pub fn text(plan _plan: Plan, context _context: Context) -> String {
  todo
}
