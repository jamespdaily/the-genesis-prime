//// How a run of the quest walker is held to the committed baseline: a line whose word falls in
//// rank, changes to another word of its rank, or keeps its word with another detail fails; a
//// word that rises is a note to re-baseline; a run that is not whole fails. Rank: completed 4,
//// achieved 3, accepted 2, stopped 1, refused 0.

import bots/quest_walk/gate.{type Line, Line}
import bots/sweep_gate.{type Verdict, BadLine, Verdict}
import gleam/list
import gleam/string
import tools/owned_test

/// Four quests: one completed, one stopped on a slot the bot has no step for, one that never
/// got an accept, and one the client's tables never let start.
fn baseline() -> List(Line) {
  [
    Line(quest_id: 3486, word: "completed", detail: "-"),
    Line(
      quest_id: 9097,
      word: "stopped",
      detail: "quest 9097 slot 0 is an objective of type 33",
    ),
    Line(quest_id: 3797, word: "refused", detail: "check 8"),
    Line(
      quest_id: 3300,
      word: "unwalkable",
      detail: "it names Prerequisite row 7455",
    ),
  ]
}

fn has(text text: String, part part: String) -> Bool {
  string.contains(text, part)
}

/// The baseline with the line of the quest changed.
fn changes(quest_id quest_id: Int, change change: fn(Line) -> Line) -> Verdict {
  let run =
    list.map(baseline(), fn(line) {
      case line.quest_id == quest_id {
        True -> change(line)
        False -> line
      }
    })
  gate.compare(baseline: baseline(), run:)
}

/// A word that fell in rank fails and names both words; another word of the same rank fails; a
/// word that rose is a note and never a failure; the same word with another detail fails and
/// says the baseline is made by hand; the same run passes with nothing to say.
pub fn walk_gate_worse_fails_better_notes_test() -> Nil {
  use <- owned_test.run(10_000)
  let same = gate.compare(baseline: baseline(), run: baseline())
  assert same == Verdict(failures: [], notes: [])
    as "nothing changed, so nothing fails and nothing is noted"
  let fell =
    changes(quest_id: 3486, change: fn(line) {
      Line(..line, word: "accepted", detail: "set aside")
    })
  let assert [failure] = fell.failures as "one line did worse, so one failure"
  assert has(failure, "quest 3486")
    && has(failure, "completed")
    && has(failure, "accepted")
    && has(failure, "fell in rank")
    as "the message names the quest, both words and the fall"
  let refused =
    changes(quest_id: 9097, change: fn(line) {
      Line(..line, word: "refused", detail: "check 8")
    })
  let assert [failure] = refused.failures
    as "a stop that became a refusal fails"
  assert has(failure, "fell in rank")
  let other =
    changes(quest_id: 3797, change: fn(line) {
      Line(..line, word: "unwalkable")
    })
  assert list.length(other.failures) == 1
    as "a word that is none of the five is rank 0 like a refusal, and another word fails"
  let assert [failure] = other.failures
  assert has(failure, "same rank")
  let rose =
    changes(quest_id: 3797, change: fn(line) {
      Line(..line, word: "completed", detail: "-")
    })
  assert rose.failures == [] as "an improvement never fails"
  let assert [note] = rose.notes as "one note for the one line that rose"
  assert has(note, "re-baseline") && has(note, "completed")
    as "the note says to re-baseline and names the new word"
  let detail =
    changes(quest_id: 9097, change: fn(line) {
      Line(..line, detail: "quest 9097 slot 0 is an objective of type 5")
    })
  let assert [failure] = detail.failures as "a changed detail is one failure"
  assert has(failure, "type 33")
    && has(failure, "type 5")
    && has(failure, "re-baseline by hand")
    as "the message names both details and says the baseline is made by hand"
}

/// A line the run lacks fails and says so, a line the baseline lacks fails, and a baseline text
/// with a line that is not three tab-separated columns, an id that is no number or a word or a
/// detail that is empty does not parse.
pub fn walk_gate_missing_or_extra_line_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let missing =
    gate.compare(
      baseline: baseline(),
      run: list.filter(baseline(), fn(line) { line.quest_id != 9097 }),
    )
  let assert [failure] = missing.failures as "the lacking line is one failure"
  assert has(failure, "quest 9097") && has(failure, "run lacks")
    as "the message names the quest and says the run lacks it"
  let extra =
    gate.compare(baseline: baseline(), run: [
      Line(quest_id: 4000, word: "completed", detail: "-"),
      ..baseline()
    ])
  let assert [failure] = extra.failures as "the new line is one failure"
  assert has(failure, "quest 4000") && has(failure, "baseline lacks")
    as "the message names the quest and says the baseline lacks it"
  assert gate.parse(text: gate.render(lines: baseline())) == Ok(baseline())
    as "a rendered baseline parses back to the same lines"
  list.each(
    [
      "3486\tcompleted\n",
      "x\tcompleted\t-\n",
      "3486\t\t-\n",
      "3486\tcompleted\t\n",
      "3486\tcompleted\t-\textra\n",
    ],
    fn(text) {
      let assert Error(BadLine(line:)) = gate.parse(text:)
        as "a line that is not whole does not parse"
      assert line == string.replace(text, "\n", "")
        as "the error names the line"
    },
  )
}
