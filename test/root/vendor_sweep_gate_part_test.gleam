//// The check part of the vendor sweep: the part runs the sweep for the seven vendors, each on a
//// fresh database, holds the run to the committed baseline, and prints the table of the
//// server's answers, the notes and the wall time it took, each line after `vendor_sweep ` for
//// the check's summary to show. The part is skipped when GENESIS_NO_CLIENT=1, as `real-start`
//// is (the `check` header).

import bots/spell_sweep
import bots/vendor_sweep
import bots/vendor_sweep/gate
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/sweep_part_support
import support/vendor_sweep_support
import tools/owned_test
import unitest

/// The committed baseline the run is held to. It records this server's own answers at the
/// commit that wrote it: nothing traces it to the client, so it holds the server to what it
/// answered then and does not say an answer is right.
const baseline_file = "test/fixture/vendor_sweep/baseline.tsv"

/// The part: the sweep of the seven vendors held to the baseline. It prints the table of each
/// stock row's answer and each note (the line to put in the baseline); a failure prints each
/// line the gate names. The run holds one line for each of the 150 `vendor_item` rows, and its
/// wall time is printed as `vendor_sweep time` and `N ms`, N a measured number, so a run over
/// the part's 60 s allowance shows.
pub fn gate_part_runs_on_fresh_databases_test() -> Nil {
  use <- owned_test.run(1_800_000)
  use <- unitest.tag("vendor_sweep")
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(baseline) = gate.parse(text:) as "the baseline file parses"
  let #(runs, took_ms) =
    spell_sweep.timed(fn() { vendor_sweep_support.run_of_all() })
  assert took_ms > 0 as "the clock moved while the seven vendors ran"
  let run = vendor_sweep_support.gate_run(runs:)
  assert list.length(run.lines) == 150 as "one line for each of the 150 rows"
  assert list.length(run.seated) == 7 as "seven vendors were seated"
  let verdict = gate.compare(baseline:, run:)
  list.each(runs, fn(vendor_run) {
    string.split(vendor_sweep.table(rows: vendor_run.rows), "\n")
    |> list.each(fn(line) {
      sweep_part_support.print_line(
        sweep: "vendor_sweep",
        kind: "table",
        text: line,
      )
    })
  })
  list.each(verdict.notes, fn(note) {
    sweep_part_support.print_line(
      sweep: "vendor_sweep",
      kind: "note",
      text: note,
    )
  })
  sweep_part_support.print_line(
    sweep: "vendor_sweep",
    kind: "time",
    text: int.to_string(took_ms) <> " ms",
  )
  assert verdict.failures == []
    as {
      "the sweep did worse than the baseline:\n"
      <> string.join(verdict.failures, "\n")
    }
}
