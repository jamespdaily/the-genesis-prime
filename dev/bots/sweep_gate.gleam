//// What the three sweeps' gates (`spell_sweep/gate`, `vendor_sweep/gate`, `item_sweep/gate`)
//// share: the verdict, a line of a baseline file that does not parse, and the comparison of a
//// run's lines to the baseline's, each gate giving its own key, its own judge of one line and
//// its own words for a line one side lacks.

import gleam/dict
import gleam/list

/// What the comparison says: failures end the gate, notes are printed.
pub type Verdict {
  Verdict(failures: List(String), notes: List(String))
}

/// A line of a baseline file that is not a line of the table.
pub type BadLine {
  BadLine(line: String)
}

/// A run's lines held to the baseline's. `whole` is what the run lacks of itself (a class or a
/// vendor not seated), the first failures. Each baseline line `compared` returns True for is
/// judged against the run's line of its key, or fails with `run_lacks` where the run has none;
/// each run line the baseline holds no key for fails with `baseline_lacks`. The failures come
/// in that order, and the notes are those of the lines judged.
pub fn compare(
  baseline baseline: List(line),
  run run: List(line),
  whole whole: List(String),
  key key: fn(line) -> key,
  compared compared: fn(line) -> Bool,
  judge judge: fn(line, line) -> Verdict,
  run_lacks run_lacks: fn(line) -> String,
  baseline_lacks baseline_lacks: fn(line) -> String,
) -> Verdict {
  let in_run = keyed(run, key)
  let in_baseline = keyed(baseline, key)
  let judged =
    list.filter(baseline, compared)
    |> list.map(fn(was) {
      case dict.get(in_run, key(was)) {
        Ok(now) -> judge(was, now)
        Error(Nil) -> Verdict(failures: [run_lacks(was)], notes: [])
      }
    })
  let new_in_run =
    list.filter_map(run, fn(now) {
      case dict.has_key(in_baseline, key(now)) {
        True -> Error(Nil)
        False -> Ok(baseline_lacks(now))
      }
    })
  Verdict(
    failures: list.flatten([
      whole,
      list.flat_map(judged, fn(verdict) { verdict.failures }),
      new_in_run,
    ]),
    notes: list.flat_map(judged, fn(verdict) { verdict.notes }),
  )
}

fn keyed(
  lines lines: List(line),
  key key: fn(line) -> key,
) -> dict.Dict(key, line) {
  list.map(lines, fn(line) { #(key(line), line) }) |> dict.from_list
}
