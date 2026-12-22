//// The list of what the server's spell plans leave out, as the coverage measure prints it: the
//// later abilities no plan is built for and the tiers 2 to 9 of planned abilities that no plan is
//// built for. The part prints each line, so a run shows what a press of those abilities meets.

import genesis_prime/data/table/loader/store as table_store
import gleam/list
import gleam/string
import tools/coverage

/// The lines of the list: the coverage measure's report of the later abilities and of the tiers,
/// each header with its count and a line for each ability or tier.
pub fn lines(tables tables: table_store.Tables) -> List(String) {
  list.append(
    string.split(coverage.later_abilities_report(tables:), "\n"),
    string.split(coverage.tier_abilities_report(tables:), "\n"),
  )
}
