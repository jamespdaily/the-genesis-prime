//// The check part of the item sweep: the part runs the sweep for every item the client gives a
//// spell on one server, holds the run to the committed baseline, and prints the table of the
//// server's answers, the notes and the wall time it took, each line after `item_sweep ` for the
//// check's summary to show. The part is skipped when GENESIS_NO_CLIENT=1, as `real-tables` is
//// (the `check` header).

import bots/item_sweep
import bots/item_sweep/gate
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/item_sweep_support
import support/sweep_part_support
import tools/owned_test
import unitest

/// The committed baseline the run is held to. It records this server's own answers at the
/// commit that wrote it: nothing traces it to the client, so it holds the server to what it
/// answered then and does not say an answer is right.
const baseline_file = "test/fixture/item_sweep/baseline.tsv"

// Whole server: the run of every item against its baseline is the item sweep's bots on a real connection, which no layer below holds
/// The run lists one line for each Item2 row the client gives a spell and equals the committed
/// baseline: a changed line fails, and the table, each note and the wall time are printed
/// (`item_sweep time`, then `N ms`, N a measured number, so a run over the part's allowance
/// shows).
pub fn the_run_lists_one_line_per_item_and_equals_the_baseline_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("item_sweep")
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(baseline) = gate.parse(text:) as "the baseline file parses"
  let run = item_sweep_support.run_of_all()
  assert run.took_ms > 0 as "the clock moved while the items were used"
  let seen = item_sweep_support.gate_run(run:)
  assert list.length(seen.lines) == list.length(run.expected)
    as "one line for each item of the client's list"
  let verdict = gate.compare(baseline:, run: seen)
  string.split(item_sweep.table(rows: run.sweep.rows), "\n")
  |> list.each(fn(line) {
    sweep_part_support.print_line(
      sweep: "item_sweep",
      kind: "table",
      text: line,
    )
  })
  list.each(verdict.notes, fn(note) {
    sweep_part_support.print_line(sweep: "item_sweep", kind: "note", text: note)
  })
  sweep_part_support.print_line(
    sweep: "item_sweep",
    kind: "time",
    text: int.to_string(run.took_ms) <> " ms",
  )
  assert verdict.failures == []
    as {
      "the sweep did worse than the baseline:\n"
      <> string.join(verdict.failures, "\n")
    }
}
