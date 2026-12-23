//// The unplanned list the spell-sweep part prints: it is the coverage run's own report of the
//// later abilities and of the ability tiers no plan is built for, split into lines, so the part
//// and the coverage run never disagree and no count is written in the part.

import bots/spell_sweep/unplanned
import gleam/int
import gleam/list
import gleam/string
import support/spell_tables
import tools/coverage
import tools/owned_test

/// A header line ends in its count in parentheses or after a colon; the lines under it start
/// with `- class`.
fn listed(lines lines: List(String)) -> List(String) {
  list.filter(lines, string.starts_with(_, "- class"))
}

/// The part's list is the coverage run's `later_abilities_report` and `tier_abilities_report`
/// text, line for line and in that order, and the later-ability header's count is the number of
/// `- class` lines under it, read from the report and not set here.
pub fn the_part_prints_the_unplanned_list_with_the_coverage_runs_functions_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- spell_tables.with_loaded_deriving(
    rows: spell_tables.fixture_rows(),
    reaching: [#("SpellLevel", 647)],
    derivations: spell_tables.plan_derivations(),
  )
  let later = coverage.later_abilities_report(tables:)
  let tiers = coverage.tier_abilities_report(tables:)
  let lines = unplanned.lines(tables)
  assert lines
    == list.append(string.split(later, "\n"), string.split(tiers, "\n"))
    as "the list is the two reports' lines, in that order"
  let later_lines = string.split(later, "\n")
  let assert [header, ..rest] = later_lines
    as "the later-abilities report has a header"
  let counted = list.length(listed(lines: rest))
  assert string.contains(header, ": " <> int.to_string(counted) <> " ")
    || string.contains(header, ": not listed")
    as "the header's count is the number of abilities listed under it"
}
