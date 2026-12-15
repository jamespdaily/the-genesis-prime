//// The check part of the spell sweep: the part runs the sweep for the six classes on real
//// tables and a fresh database, holds the run to the committed baseline, and prints the wall
//// time it took. The part is skipped when GENESIS_NO_CLIENT=1, as `real-start` is
//// (the `check` header).

import bots/spell_sweep
import bots/spell_sweep/gate
import gleam/int
import gleam/io
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/spell_sweep_support
import tools/owned_test
import unitest

/// The committed baseline the run is held to.
const baseline_file = "test/fixture/spell_sweep/baseline.tsv"

/// The part: the sweep of the six classes held to the baseline. A failure prints each line the
/// gate names; a note prints the line to put in the baseline.
pub fn gate_part_runs_on_fresh_database_and_skips_without_client_test() -> Nil {
  use <- owned_test.run(1_800_000)
  use <- unitest.tag("spell_sweep")
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(baseline) = gate.parse(text:) as "the baseline file parses"
  let run =
    spell_sweep_support.gate_run(runs: spell_sweep_support.run_of(
      faction_id: spell_sweep_support.gate_faction,
    ))
  let verdict = gate.compare(baseline:, run:)
  list.each(verdict.notes, io.println)
  assert verdict.failures == []
    as {
      "the sweep did worse than the baseline:\n"
      <> string.join(verdict.failures, "\n")
    }
}

/// The first run posts its wall time before the part joins CI: the part prints
/// `spell-sweep wall time: N ms` for a run of the six classes made here and not the kept one of
/// the part's other test, and N is a measured number.
pub fn gate_part_wall_time_is_measured_test() -> Nil {
  use <- owned_test.run(1_800_000)
  use <- unitest.tag("spell_sweep")
  use <- unitest.guard(client_tables.present())
  let #(runs, took_ms) =
    spell_sweep.timed(fn() {
      list.map(gate.classes, fn(class_id) {
        spell_sweep_support.run_class(
          class_id:,
          faction_id: spell_sweep_support.gate_faction,
        )
      })
    })
  assert list.length(runs) == 6 as "the six classes ran"
  assert took_ms > 0 as "the clock moved while the six classes ran"
  io.println("spell-sweep wall time: " <> int.to_string(took_ms) <> " ms")
}
