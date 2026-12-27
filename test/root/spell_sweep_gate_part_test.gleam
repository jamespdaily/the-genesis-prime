//// The check part of the spell sweep: the part runs the sweep for the six classes on real
//// tables and a fresh database, holds the run to the committed baseline, and prints the table
//// of the server's answers, the notes and the wall time it took, each line after `spell_sweep `
//// for the check's summary to show. The part is skipped when GENESIS_NO_CLIENT=1, as
//// `real-tables` is (the `check` header).

import bots/spell_sweep
import bots/spell_sweep/gate
import bots/spell_sweep/unplanned
import gleam/bool
import gleam/float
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
/// The run's wall time is posted before the part joins CI. The test measures nothing: the time is
/// taken where the run is made (`spell_sweep.timed`, in `spell_sweep_support.tiered_run_of`, on
/// the real clock, the tier passes included). The test reads it, checks that the six classes ran
/// and that the time is above 0, and prints `spell_sweep time` and `N ms` for the check's summary.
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
/// planted line fails on no crash. A line written while the bot played the character again and
/// saved a tier pass fails with its class named and flags no row.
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
  // Lines written while a bot played again and saved a tier pass belong to no row, and fail the
  // part by class.
  let outside =
    list.map(runs, fn(run) {
      spell_sweep_support.ClassRun(
        ..run,
        sweep: spell_sweep.Sweep(..run.sweep, outside: ["planted relog line"]),
      )
    })
  let relog_lines = fn(failures: List(String)) {
    list.filter(failures, string.contains(_, "planted relog line"))
  }
  assert relog_lines(spell_sweep_support.part_failures(baseline:, runs:)) == []
    as "the run as it is has no line outside a press"
  assert list.length(
      relog_lines(spell_sweep_support.part_failures(baseline:, runs: outside)),
    )
    == list.length(outside)
    as "each class's line written while it played again fails the part, naming the class"
  assert crashes(spell_sweep_support.part_failures(baseline:, runs: outside))
    == []
    as "a line outside a press is not given to a row"
}

// Whole server: the gate part's bots stand with a creature and a grouped ally on a real connection, and only the server's frames say where each stands and who is grouped
/// Each press of the part's run was made with the creature alive and within 3 m of the
/// character, and the ally in the group: a scene that drifted would read as a press that
/// reached nothing.
pub fn every_press_was_made_with_the_creature_near_and_the_ally_grouped_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("spell_sweep")
  use <- unitest.guard(client_tables.present())
  let runs =
    spell_sweep_support.tiered_run_of(
      faction_id: spell_sweep_support.gate_faction,
    ).0
  let drifted =
    list.flat_map(runs, fn(run) {
      list.filter_map(run.sweep.rows, fn(row) {
        let dx = row.scene.caster.0 -. row.scene.creature.0
        let dz = row.scene.caster.2 -. row.scene.creature.2
        case
          row.scene.creature_alive
          && row.scene.ally_grouped
          && dx *. dx +. dz *. dz <=. 9.0
        {
          True -> Error(Nil)
          False ->
            Ok(
              "class "
              <> int.to_string(run.class_id)
              <> " spell "
              <> int.to_string(row.expected.spell4_id)
              <> ": creature alive "
              <> bool.to_string(row.scene.creature_alive)
              <> ", ally grouped "
              <> bool.to_string(row.scene.ally_grouped)
              <> ", squared distance "
              <> float.to_string(dx *. dx +. dz *. dz),
            )
        }
      })
    })
  assert drifted == [] as string.join(drifted, "\n")
}
