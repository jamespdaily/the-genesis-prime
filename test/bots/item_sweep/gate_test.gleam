//// How a run of the item sweep is held to the committed baseline: a line whose word falls in
//// rank, changes to another word of its rank, or whose item's fate differs fails; a word that
//// rises is a note to re-baseline; a run that is not whole (a missing line, a new one, no seat)
//// fails. Rank: cast and effect 2, no target 1, the rest 0.

import bots/item_sweep/gate.{type Line, Line, Run}
import bots/sweep_gate.{type Verdict, BadLine, Verdict}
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
      gave: "-",
      sample: True,
    ),
    Line(
      item2_id: 2277,
      spell4_id: 1272,
      word: "started",
      detail: "kept",
      gave: "-",
      sample: False,
    ),
    Line(
      item2_id: 12_631,
      spell4_id: 42_389,
      word: "refused 17",
      detail: "kept",
      gave: "-",
      sample: True,
    ),
    Line(
      item2_id: 6003,
      spell4_id: 7077,
      word: "refused 285",
      detail: "kept",
      gave: "-",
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
    changes(item2_id: 12_631, change: fn(line) { Line(..line, word: "cast") })
  assert rose.failures == [] as "an improvement of the word alone never fails"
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
      gave: "-",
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
  // The baseline file: six tab columns, `-` where the item is no sample and where the use gave
  // nothing, and what render writes parses back; a line that is not a line is named.
  let text = gate.render(lines: baseline())
  assert gate.parse(text:) == Ok(baseline()) as "what render writes parses back"
  let assert [first, second, ..] = string.split(text, "\n")
  assert first == "446\t365\tcast\tremoved\tsample\t-"
    as "six tab columns, the sample column `sample` and the gave column `-`"
  assert string.ends_with(second, "\t-\t-")
    as "`-` where the item is no sample and where the use gave nothing"
  let bad = "446\t365\tcast\tremoved"
  assert gate.parse(text: text <> bad <> "\n") == Error(BadLine(line: bad))
    as "a line of four columns is named"
  let bad_number = "one\t365\tcast\tremoved\t-\t-"
  assert gate.parse(text: bad_number <> "\n")
    == Error(BadLine(line: bad_number))
    as "a column that is no number is named"
}

/// A word that rises while the item's fate changes is a failure, not a note: the use of an
/// item that was kept and is now removed changed what the server does, whatever its word says.
pub fn a_rise_that_changes_what_became_of_the_item_fails_and_a_rise_alone_is_a_note_test() -> Nil {
  use <- owned_test.run(10_000)
  let no_target = Line(..baseline_line(), word: "no target", detail: "removed")
  let run = fn(now: Line) {
    gate.compare(baseline: [no_target], run: Run(seated: True, lines: [now]))
  }
  let rose_and_kept = run(Line(..no_target, word: "effect", detail: "kept"))
  let assert [failure] = rose_and_kept.failures
    as "no target removed -> effect kept is one failure"
  assert has(failure, "removed")
    && has(failure, "kept")
    && has(failure, "re-baseline")
    as "the failure names both fates and says the baseline is made by hand"
  assert rose_and_kept.notes == [] as "a failing line is no note"
  let rose_alone = run(Line(..no_target, word: "effect"))
  assert rose_alone.failures == []
    as "a rise with the fate unchanged never fails"
  let assert [note] = rose_alone.notes
    as "a rise with the fate unchanged is one note"
  assert has(note, "re-baseline") && has(note, "effect")
    as "the note says to re-baseline and names the new word"
  let fell_and_kept = run(Line(..no_target, word: "refused 17", detail: "kept"))
  let assert [failure] = fell_and_kept.failures
    as "a fall that changes the fate fails once"
  assert has(failure, "fell in rank") && has(failure, "removed")
    as "the failure names the fall and the fate"
}

fn baseline_line() -> Line {
  Line(
    item2_id: 446,
    spell4_id: 365,
    word: "cast",
    detail: "removed",
    gave: "-",
    sample: False,
  )
}

/// A "no target" use that gave a buff or a recipe is held to it: a baseline line that gave
/// `buff:` and runs as `-` lost its effect, a changed id list changed it, both fail and name the
/// two texts. A `-` that becomes a gave is a note to re-baseline, as a rise of the word is. The
/// baseline written before the sixth column holds five columns, and its lines parse with the gave
/// `-`.
pub fn a_lost_or_changed_gave_fails_the_gate_and_a_gave_where_the_baseline_had_none_is_a_note_test() -> Nil {
  use <- owned_test.run(10_000)
  let gave_buff =
    Line(
      ..baseline_line(),
      word: "no target",
      detail: "removed",
      gave: "buff:79960,79961",
    )
  let run = fn(was: Line, now: Line) {
    gate.compare(baseline: [was], run: Run(seated: True, lines: [now]))
  }
  let lost = run(gave_buff, Line(..gave_buff, gave: "-"))
  let assert [failure] = lost.failures as "a lost buff is one failure"
  assert has(failure, "item 446")
    && has(failure, "buff:79960,79961")
    && has(failure, "gave")
    as "the failure names the item and the gave the baseline held"
  assert lost.notes == [] as "a failing line is no note"
  let changed = run(gave_buff, Line(..gave_buff, gave: "buff:79960"))
  let assert [failure] = changed.failures as "a changed id list is one failure"
  assert has(failure, "buff:79960,79961") && has(failure, "buff:79960")
    as "the failure names both id lists"
  let swapped = run(gave_buff, Line(..gave_buff, gave: "schematic:41"))
  assert list.length(swapped.failures) == 1
    as "a buff that became a recipe is one failure"
  let same = run(gave_buff, gave_buff)
  assert same == Verdict(failures: [], notes: [])
    as "the same gave passes with nothing to say"
  let none = Line(..gave_buff, gave: "-")
  let appeared = run(none, gave_buff)
  assert appeared.failures == []
    as "a gave where the baseline had none never fails"
  let assert [note] = appeared.notes as "a new gave is one note"
  assert has(note, "re-baseline") && has(note, "buff:79960,79961")
    as "the note says to re-baseline and names the gave"
  // The file before the sixth column: five columns, and its use gave nothing.
  let assert Ok([old]) = gate.parse(text: "446\t365\tno target\tremoved\t-\n")
    as "a five-column line parses"
  assert old.gave == "-" as "a five-column line gave `-`"
  let assert Ok([new]) =
    gate.parse(text: "446\t365\tno target\tremoved\t-\tbuff:1,2\n")
    as "a six-column line parses"
  assert new.gave == "buff:1,2" as "a six-column line keeps its gave"
}
