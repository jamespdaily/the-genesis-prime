//// The check part of the spell sweep: the part runs the sweep for the six classes on real
//// tables and a fresh database, holds the run to the committed baseline, and prints the table
//// of the server's answers, the notes and the wall time it took, each line after `spell_sweep `
//// for the check's summary to show. The part is skipped when GENESIS_NO_CLIENT=1, as
//// `real-start` is (the `check` header).

import bots/spell_sweep
import bots/spell_sweep/gate
import bots/spell_sweep/unplanned
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/spell_sweep_support
import support/sweep_part_support
import tools/owned_test
import unitest

/// The committed baseline the run is held to. It records this server's own answers at the
/// commit that wrote it, taken at the faction `spell_sweep_support.gate_faction`: nothing traces
/// it to the client, so it holds the server to what it answered then and does not say an
/// answer is right.
const baseline_file = "test/fixture/spell_sweep/baseline.tsv"

// Whole server: the gate part runs the spell sweep of the six classes' bots on a fresh database and a real connection, which no layer below holds
/// The part: the sweep of the six classes held to the baseline. It prints the table of each
/// ability's answer and each note (the line to put in the baseline); a failure prints each line
/// the gate names.
pub fn gate_part_runs_on_fresh_database_and_skips_without_client_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("spell_sweep")
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(baseline) = gate.parse(text:) as "the baseline file parses"
  let runs =
    spell_sweep_support.tiered_run_of(
      faction_id: spell_sweep_support.gate_faction,
    ).0
  let verdict =
    gate.compare(baseline:, run: spell_sweep_support.gate_run(runs:))
  list.each(runs, fn(run) {
    string.split(spell_sweep.table(rows: run.sweep.rows), "\n")
    |> list.each(fn(line) {
      sweep_part_support.print_line(
        sweep: "spell_sweep",
        kind: "table",
        text: line,
      )
    })
  })
  list.each(verdict.notes, fn(note) {
    sweep_part_support.print_line(
      sweep: "spell_sweep",
      kind: "note",
      text: note,
    )
  })
  list.each(unplanned.lines(client_tables.every_table()), fn(line) {
    sweep_part_support.print_line(
      sweep: "spell_sweep",
      kind: "unplanned",
      text: line,
    )
  })
  let failures = spell_sweep_support.part_failures(baseline:, runs:)
  list.each(failures, fn(failure) {
    sweep_part_support.print_line(
      sweep: "spell_sweep",
      kind: "failure",
      text: failure,
    )
  })
  assert failures == []
    as {
      "the sweep crashed, was refused without a reason, contradicts the plans or did worse than the baseline:\n"
      <> string.join(failures, "\n")
    }
}

// Whole server: the gate part runs the spell sweep of the six classes' bots on a fresh database and a real connection, which no layer below holds
/// The first run posts its wall time before the part joins CI: the part prints
/// `spell_sweep time` and `N ms` for the run of the six classes, tier passes included, and N is
/// the measured time of the run the part's other tests read.
pub fn gate_part_wall_time_is_measured_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("spell_sweep")
  use <- unitest.guard(client_tables.present())
  let #(runs, took_ms) =
    spell_sweep_support.tiered_run_of(
      faction_id: spell_sweep_support.gate_faction,
    )
  assert list.length(runs) == 6 as "the six classes ran"
  assert took_ms > 0 as "the clock moved while the six classes ran"
  sweep_part_support.print_line(
    sweep: "spell_sweep",
    kind: "time",
    text: int.to_string(took_ms) <> " ms",
  )
}

// Whole server: the gate part runs the spell sweep of the six classes' bots on a fresh database and a real connection, which no layer below holds
/// The part fails on a crash flag: a run whose first row has an error line in its window (planted
/// here, as the crash watch would take it) fails with that row named, and the same run with no
/// planted line fails on no crash.
pub fn the_gate_part_fails_on_a_planted_crash_flag_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("spell_sweep")
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(baseline) = gate.parse(text:) as "the baseline file parses"
  let runs =
    spell_sweep_support.tiered_run_of(
      faction_id: spell_sweep_support.gate_faction,
    ).0
  let crashes = fn(failures: List(String)) {
    list.filter(failures, string.contains(_, "planted crash line"))
  }
  assert crashes(spell_sweep_support.part_failures(baseline:, runs:)) == []
    as "the run as it is has no crash"
  let planted =
    list.map(runs, fn(run) {
      let assert [first, ..rest] = run.sweep.rows
        as "the class swept at least one ability"
      let rows = [
        spell_sweep.Row(..first, crash: ["planted crash line"]),
        ..rest
      ]
      spell_sweep_support.ClassRun(
        ..run,
        sweep: spell_sweep.Sweep(..run.sweep, rows:),
      )
    })
  assert list.length(
      crashes(spell_sweep_support.part_failures(baseline:, runs: planted)),
    )
    == list.length(planted)
    as "each class's planted crash fails the part, naming its row"
}
