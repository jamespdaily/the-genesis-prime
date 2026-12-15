//// How a run of the vendor sweep is held to the committed baseline: a line whose word falls in
//// rank, changes to another refusal, or whose credits differ fails; a word that rises is a note
//// to re-baseline; a run that is not whole (a missing line, a new one, a vendor not seated)
//// fails. Rank: bought and sold 2, not offered 1, refused and no answer 0.

import bots/sweep_gate.{BadLine}
import bots/vendor_sweep/gate.{type Line, Line, Run}
import gleam/list
import gleam/string
import tools/owned_test

/// Two vendors, each with three rows: an offered item bought and sold, one refused, one not
/// offered.
fn baseline() -> List(Line) {
  list.flat_map([28_739, 27_039], fn(creature_id) {
    [
      Line(
        creature_id:,
        position: 1,
        item2_id: 14_838,
        buy: "bought",
        sell: "sold",
        spent: 67,
        gained: 10,
        sample: creature_id == 28_739,
      ),
      Line(
        creature_id:,
        position: 2,
        item2_id: 12_044,
        buy: "refused 20",
        sell: "not tried",
        spent: 0,
        gained: 0,
        sample: False,
      ),
      Line(
        creature_id:,
        position: 3,
        item2_id: 12_078,
        buy: "not offered",
        sell: "not offered",
        spent: 0,
        gained: 0,
        sample: False,
      ),
    ]
  })
}

fn seated() -> List(Int) {
  [28_739, 27_039]
}

fn has(text text: String, part part: String) -> Bool {
  string.contains(text, part)
}

/// The baseline with the line of Item2 14838 at vendor 28739 changed.
fn changes(change change: fn(Line) -> Line) -> sweep_gate.Verdict {
  let run =
    list.map(baseline(), fn(line) {
      case line.creature_id == 28_739 && line.item2_id == 14_838 {
        True -> change(line)
        False -> line
      }
    })
  gate.compare(baseline: baseline(), run: Run(seated: seated(), lines: run))
}

/// A run equal to the baseline passes with nothing to say.
pub fn gate_equal_run_passes_test() -> Nil {
  use <- owned_test.run(10_000)
  let verdict =
    gate.compare(
      baseline: baseline(),
      run: Run(seated: seated(), lines: baseline()),
    )
  assert verdict == sweep_gate.Verdict(failures: [], notes: [])
    as "nothing changed, so nothing fails and nothing is noted"
}

/// A buy that was "bought" and is "refused 20" now falls in rank and fails, naming the vendor,
/// the item and both words.
pub fn gate_word_falling_in_rank_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let verdict = changes(fn(line) { Line(..line, buy: "refused 20", spent: 0) })
  let assert [failure] = verdict.failures
    as "one line did worse, so one failure"
  assert has(failure, "28739") && has(failure, "14838")
    as "the message names the vendor and the item"
  assert has(failure, "bought") && has(failure, "refused 20")
    as "the message names both words"
}

/// A refusal that becomes another refusal code ("refused 20" to "refused 27") has the same
/// rank and fails: a player would meet another error.
pub fn gate_refusal_becoming_another_refusal_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let run =
    list.map(baseline(), fn(line) {
      case line.item2_id == 12_044 {
        True -> Line(..line, buy: "refused 27")
        False -> line
      }
    })
  let verdict =
    gate.compare(baseline: baseline(), run: Run(seated: seated(), lines: run))
  assert list.length(verdict.failures) == 2 as "the item at both vendors"
  let assert Ok(failure) = list.first(verdict.failures)
  assert has(failure, "refused 20") && has(failure, "refused 27")
    as "the message names both codes"
  assert verdict.notes == [] as "a failure is not also a note"
}

/// Credits spent or gained that differ from the baseline fail, though the words are equal,
/// and the failure says the baseline is re-made by hand.
pub fn gate_credits_that_differ_fail_test() -> Nil {
  use <- owned_test.run(10_000)
  let spent = changes(fn(line) { Line(..line, spent: 70) })
  let assert [failure] = spent.failures as "a price that changed is one failure"
  assert has(failure, "67") && has(failure, "70") && has(failure, "re-baseline")
    as "the message names both amounts and says to re-baseline"
  let gained = changes(fn(line) { Line(..line, gained: 9) })
  let assert [failure] = gained.failures
    as "a sale pay that changed is one failure"
  assert has(failure, "10") && has(failure, "9")
    as "the message names both amounts"
}

/// A word that rises in rank ("refused 20" to "bought") never fails, and the run says to
/// re-baseline and names the new word.
pub fn gate_word_rising_in_rank_passes_with_a_note_test() -> Nil {
  use <- owned_test.run(10_000)
  let run =
    list.map(baseline(), fn(line) {
      case line.item2_id == 12_044 {
        True -> Line(..line, buy: "bought", sell: "sold", spent: 30, gained: 4)
        False -> line
      }
    })
  let verdict =
    gate.compare(baseline: baseline(), run: Run(seated: seated(), lines: run))
  assert verdict.failures == [] as "an improvement never fails"
  assert list.length(verdict.notes) == 2
    as "one note for the item at each vendor"
  let assert Ok(note) = list.first(verdict.notes)
  assert has(note, "re-baseline") && has(note, "bought")
    as "the note says to re-baseline and names the new word"
}

/// A line the run lacks fails, naming it.
pub fn gate_baseline_line_missing_from_the_run_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let run = list.filter(baseline(), fn(line) { line.item2_id != 12_078 })
  let verdict =
    gate.compare(baseline: baseline(), run: Run(seated: seated(), lines: run))
  assert list.length(verdict.failures) == 2 as "the row at both vendors"
  let assert Ok(failure) = list.first(verdict.failures)
  assert has(failure, "12078") && has(failure, "missing")
    as "the message names the item and says the run lacks it"
}

/// A line the baseline lacks fails, naming it.
pub fn gate_run_line_missing_from_the_baseline_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let extra =
    Line(
      creature_id: 28_739,
      position: 9,
      item2_id: 13_176,
      buy: "bought",
      sell: "sold",
      spent: 525,
      gained: 78,
      sample: False,
    )
  let verdict =
    gate.compare(
      baseline: baseline(),
      run: Run(seated: seated(), lines: list.append(baseline(), [extra])),
    )
  let assert [failure] = verdict.failures as "the new row is one failure"
  assert has(failure, "13176") && has(failure, "baseline")
    as "the message names the item and says the baseline lacks it"
}

/// A vendor the baseline holds and the run did not seat fails, though every line it does hold
/// equals the baseline's.
pub fn gate_vendor_not_seated_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let run = list.filter(baseline(), fn(line) { line.creature_id != 27_039 })
  let verdict =
    gate.compare(baseline: baseline(), run: Run(seated: [28_739], lines: run))
  assert list.any(verdict.failures, fn(failure) {
    has(failure, "27039") && has(failure, "seated")
  })
    as "the failure names the vendor that was not seated"
}

/// The baseline file's lines have eight tab columns, `-` where no sample is named, and the
/// parse of what render writes is the lines; a line that is not a line is an error that names
/// it.
pub fn baseline_text_parses_and_a_bad_line_is_named_test() -> Nil {
  use <- owned_test.run(10_000)
  let text = gate.render(lines: baseline())
  assert gate.parse(text:) == Ok(baseline()) as "what render writes parses back"
  let assert [first, second, ..] = string.split(text, "\n")
  assert first == "28739\t1\t14838\tbought\tsold\t67\t10\tsample"
    as "eight tab columns, the sample column `sample`"
  assert string.ends_with(second, "\t-") as "`-` where the item is no sample"
  let bad = "28739\t1\t14838\tbought\tsold\t67"
  assert gate.parse(text: text <> bad <> "\n") == Error(BadLine(line: bad))
    as "a line of six columns is named"
  let bad_number = "28739\tone\t14838\tbought\tsold\t67\t10\t-"
  assert gate.parse(text: bad_number <> "\n")
    == Error(BadLine(line: bad_number))
    as "a column that is no number is named"
}
