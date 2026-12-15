//// How a run of the item sweep is held to the committed baseline: a line whose word falls in
//// rank, changes to another word of its rank, or whose item's fate differs fails; a word that
//// rises is a note to re-baseline; a run that is not whole (a missing line, a new one, no seat)
//// fails. Rank: cast and effect 2, started, confirmed and no target 1, the rest 0.

import bots/item_sweep/gate.{type Line, Line, Run}
import bots/spell_sweep/gate.{type Verdict, BadLine, Verdict} as spell_gate
import gleam/list
import gleam/string
import tools/owned_test

/// Four items: a cast that consumed the item (the sample), a started cast, a refusal 17 and a
/// refusal 285.
fn baseline() -> List(Line) {
  [
    Line(
      item2_id: 446,
      spell4_id: 365,
      word: "cast",
      detail: "removed",
      sample: True,
    ),
    Line(
      item2_id: 2277,
      spell4_id: 1272,
      word: "started",
      detail: "kept",
      sample: False,
    ),
    Line(
      item2_id: 12_631,
      spell4_id: 42_389,
      word: "refused 17",
      detail: "kept",
      sample: True,
    ),
    Line(
      item2_id: 6003,
      spell4_id: 7077,
      word: "refused 285",
      detail: "kept",
      sample: False,
    ),
  ]
}

fn has(text text: String, part part: String) -> Bool {
  string.contains(text, part)
}

/// The baseline with the line of the item changed.
fn changes(item2_id item2_id: Int, change change: fn(Line) -> Line) -> Verdict {
  let run =
    list.map(baseline(), fn(line) {
      case line.item2_id == item2_id {
        True -> change(line)
        False -> line
      }
    })
  gate.compare(baseline: baseline(), run: Run(seated: True, lines: run))
}

pub fn the_gate_passes_the_same_and_fails_a_fall_a_changed_detail_or_a_missing_line_test() -> Nil {
  use <- owned_test.run(10_000)
  // The same run passes with nothing to say.
  let same =
    gate.compare(
      baseline: baseline(),
      run: Run(seated: True, lines: baseline()),
    )
  assert same == Verdict(failures: [], notes: [])
    as "nothing changed, so nothing fails and nothing is noted"
  // A fall in rank fails, naming the item and both words.
  let fell =
    changes(item2_id: 446, change: fn(line) {
      Line(..line, word: "refused 17", detail: "kept")
    })
  let assert [failure] = fell.failures as "one line did worse, so one failure"
  assert has(failure, "item 446")
    && has(failure, "cast")
    && has(failure, "refused 17")
    && has(failure, "fell in rank")
    as "the message names the item, both words and the fall"
  // Another word of the same rank fails: a refusal that became another refusal.
  let other =
    changes(item2_id: 12_631, change: fn(line) {
      Line(..line, word: "refused 25")
    })
  let assert [failure] = other.failures as "another refusal is one failure"
  assert has(failure, "refused 17")
    && has(failure, "refused 25")
    && has(failure, "same rank")
    as "the message names both refusals"
  let none =
    changes(item2_id: 6003, change: fn(line) { Line(..line, word: "none") })
  assert list.length(none.failures) == 1
    as "a refusal that became silence is the same rank and fails"
  // A rise is a note and never a failure.
  let rose =
    changes(item2_id: 12_631, change: fn(line) {
      Line(..line, word: "cast", detail: "removed")
    })
  assert rose.failures == [] as "an improvement never fails"
  let assert [note] = rose.notes as "one note for the one line that rose"
  assert has(note, "re-baseline") && has(note, "cast")
    as "the note says to re-baseline and names the new word"
  // The same word with another fate of the item fails, and says to re-baseline by hand.
  let detail =
    changes(item2_id: 446, change: fn(line) { Line(..line, detail: "lowered") })
  let assert [failure] = detail.failures as "a changed detail is one failure"
  assert has(failure, "removed")
    && has(failure, "lowered")
    && has(failure, "re-baseline")
    as "the message names both fates and says the baseline is made by hand"
  // A changed spell or sample flag fails.
  assert list.length(
      changes(item2_id: 446, change: fn(line) { Line(..line, spell4_id: 366) }).failures,
    )
    == 1
    as "an item whose spell changed fails"
  assert list.length(
      changes(item2_id: 446, change: fn(line) { Line(..line, sample: False) }).failures,
    )
    == 1
    as "an item whose sample flag changed fails"
  // A line the run lacks fails, and so does one the baseline lacks.
  let missing =
    gate.compare(
      baseline: baseline(),
      run: Run(
        seated: True,
        lines: list.filter(baseline(), fn(line) { line.item2_id != 2277 }),
      ),
    )
  let assert [failure] = missing.failures as "the lacking line is one failure"
  assert has(failure, "item 2277") && has(failure, "run lacks")
    as "the message names the item and says the run lacks it"
  let extra =
    Line(
      item2_id: 13_176,
      spell4_id: 9,
      word: "cast",
      detail: "removed",
      sample: False,
    )
  let new =
    gate.compare(
      baseline: baseline(),
      run: Run(seated: True, lines: list.append(baseline(), [extra])),
    )
  let assert [failure] = new.failures as "the new line is one failure"
  assert has(failure, "item 13176") && has(failure, "baseline lacks")
    as "the message names the item and says the baseline lacks it"
  // A run that never seated the bot fails though each line equals the baseline's.
  let unseated =
    gate.compare(
      baseline: baseline(),
      run: Run(seated: False, lines: baseline()),
    )
  let assert [failure] = unseated.failures as "no seat is one failure"
  assert has(failure, "not seated") as "the message says the bot was not seated"
  // The baseline file: five tab columns, `-` where the item is no sample, and what render
  // writes parses back; a line that is not a line is named.
  let text = gate.render(lines: baseline())
  assert gate.parse(text:) == Ok(baseline()) as "what render writes parses back"
  let assert [first, second, ..] = string.split(text, "\n")
  assert first == "446\t365\tcast\tremoved\tsample"
    as "five tab columns, the sample column `sample`"
  assert string.ends_with(second, "\t-") as "`-` where the item is no sample"
  let bad = "446\t365\tcast\tremoved"
  assert gate.parse(text: text <> bad <> "\n") == Error(BadLine(line: bad))
    as "a line of four columns is named"
  let bad_number = "one\t365\tcast\tremoved\t-"
  assert gate.parse(text: bad_number <> "\n")
    == Error(spell_gate.BadLine(line: bad_number))
    as "a column that is no number is named"
}
