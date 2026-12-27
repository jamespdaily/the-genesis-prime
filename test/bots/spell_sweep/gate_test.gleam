//// How a run of the sweep is held to the committed baseline: a spell whose result is not the
//// baseline's and not a rise in rank fails, one that rises is a line to re-baseline, and a run
//// that is not whole (a missing spell, a new one, fewer than six classes) fails.

import bots/spell_sweep/gate.{type Line, Line, Run}
import bots/sweep_gate
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/spell_sweep_support
import tools/owned_test
import unitest

const baseline_file = "test/fixture/spell_sweep/baseline.tsv"

fn whole_run(result result: String) -> List(Line) {
  list.flat_map(gate.classes, fn(class_id) {
    [
      Line(class_id:, spell4_id: class_id * 1000, result:, sample: False),
      Line(
        class_id:,
        spell4_id: class_id * 1000 + 1,
        result: "cast",
        sample: True,
      ),
    ]
  })
}

fn string_has(text text: String, part part: String) -> Bool {
  string.contains(text, part)
}

/// A run equal to the baseline passes with nothing to say.
pub fn gate_equal_run_passes_test() -> Nil {
  use <- owned_test.run(10_000)
  let lines = whole_run(result: "cast")
  let verdict =
    gate.compare(baseline: lines, run: Run(seated: gate.classes, lines:))
  assert verdict == sweep_gate.Verdict(failures: [], notes: [])
    as "nothing changed, so nothing fails and nothing is noted"
}

/// A spell that was "cast" in the baseline and is "refused 15" now fails, and the message
/// names the class, the spell id and both results.
pub fn gate_cast_to_refused_fails_naming_spell_test() -> Nil {
  use <- owned_test.run(10_000)
  let baseline = whole_run(result: "cast")
  let run =
    list.map(baseline, fn(line) {
      case line.class_id == 3 && line.spell4_id == 3000 {
        True -> Line(..line, result: "refused 15")
        False -> line
      }
    })
  let verdict =
    gate.compare(baseline:, run: Run(seated: gate.classes, lines: run))
  let assert [failure] = verdict.failures
    as "one spell did worse, so one failure"
  assert string_has(failure, "class 3") as "the message names the class"
  assert string_has(failure, "3000") as "the message names the spell id"
  assert string_has(failure, "cast") && string_has(failure, "refused 15")
    as "the message names both results"
}

/// A spell that was "refused 15" in the baseline and is "cast" now never fails, and the run
/// prints the line to put in the baseline.
pub fn gate_refused_to_cast_passes_with_rebaseline_line_test() -> Nil {
  use <- owned_test.run(10_000)
  let baseline = whole_run(result: "refused 15")
  let run = whole_run(result: "cast")
  let verdict =
    gate.compare(baseline:, run: Run(seated: gate.classes, lines: run))
  assert verdict.failures == [] as "an improvement never fails"
  assert list.length(verdict.notes) == 6
    as "one re-baseline line for each of the six spells that improved"
  let assert Ok(note) = list.first(verdict.notes)
  assert string_has(note, "re-baseline") && string_has(note, "cast")
    as "the note says to re-baseline and names the new result"
}

/// The baseline with the spell 3000 of class 3 answering `was`, and the run with it answering
/// `now`: the verdict of the gate on that one change.
fn one_spell_changes(was was: String, now now: String) -> sweep_gate.Verdict {
  let baseline =
    list.map(whole_run(result: "cast"), fn(line) {
      case line.spell4_id == 3000 {
        True -> Line(..line, result: was)
        False -> line
      }
    })
  let run =
    list.map(baseline, fn(line) {
      case line.spell4_id == 3000 {
        True -> Line(..line, result: now)
        False -> line
      }
    })
  gate.compare(baseline:, run: Run(seated: gate.classes, lines: run))
}

/// A line that loses the foe or the ally it reached fails, as does one that loses what it did
/// to its caster; a line that reaches more is a note to re-baseline.
pub fn losing_a_reached_foe_or_ally_fails_the_gate_and_gaining_one_is_a_note_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #("foe", "nothing"),
      #("foe", "self"),
      #("foe", "ally"),
      #("foe", "refused 51"),
      #("ally", "nothing"),
      #("ally", "foe"),
      #("foe+ally", "foe"),
      #("foe+ally", "ally"),
      #("self", "nothing"),
      #("summon", "self"),
    ],
    fn(change) {
      let #(was, now) = change
      let verdict = one_spell_changes(was:, now:)
      let assert [failure] = verdict.failures
        as { was <> " to " <> now <> " is one failure" }
      assert string_has(failure, "3000")
        && string_has(failure, was)
        && string_has(failure, now)
        as { "the message names the spell and both words: " <> failure }
      assert verdict.notes == [] as "a failure is not also a note"
    },
  )
  list.each(
    [
      #("nothing", "foe"),
      #("nothing", "ally"),
      #("nothing", "self"),
      #("self", "foe"),
      #("summon", "ally"),
      #("foe", "foe+ally"),
      #("ally", "foe+ally"),
      #("refused 51", "nothing"),
      #("confirmed", "self"),
    ],
    fn(change) {
      let #(was, now) = change
      let verdict = one_spell_changes(was:, now:)
      assert verdict.failures == []
        as { was <> " to " <> now <> " does not fail" }
      let assert [note] = verdict.notes
        as { was <> " to " <> now <> " is a note" }
      assert string_has(note, "re-baseline") && string_has(note, now)
        as { "the note says to re-baseline: " <> note }
    },
  )
}

/// A planned spell the server now refuses as unknown ("refused 151" to "refused 4") fails: a
/// player would meet it, and the answer is not a rise.
pub fn gate_refusal_to_unknown_spell_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let verdict = one_spell_changes(was: "refused 151", now: "refused 4")
  let assert [failure] = verdict.failures
    as "the refusal that became another one is one failure"
  assert string_has(failure, "3000")
    && string_has(failure, "refused 151")
    && string_has(failure, "refused 4")
    as "the message names the spell and both results"
  assert verdict.notes == [] as "a failure is not also a note"
}

/// A spell that was refused and now gets no answer ("refused 51" to "none") fails.
pub fn gate_refusal_to_no_answer_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let verdict = one_spell_changes(was: "refused 51", now: "none")
  let assert [failure] = verdict.failures
    as "the refusal that became silence is one failure"
  assert string_has(failure, "3000")
    && string_has(failure, "refused 51")
    && string_has(failure, "none")
    as "the message names the spell and both results"
}

/// A spell the server confirmed and now does not answer ("confirmed" to "none") fails.
pub fn gate_confirmed_to_no_answer_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let verdict = one_spell_changes(was: "confirmed", now: "none")
  let assert [failure] = verdict.failures
    as "the confirmation that became silence is one failure"
  assert string_has(failure, "3000")
    && string_has(failure, "confirmed")
    && string_has(failure, "none")
    as "the message names the spell and both results"
}

/// A spell the run lacks and a spell the baseline lacks each fail.
pub fn gate_missing_or_new_spell_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let baseline = whole_run(result: "cast")
  let lacking = list.filter(baseline, fn(line) { line.spell4_id != 7000 })
  let verdict =
    gate.compare(baseline:, run: Run(seated: gate.classes, lines: lacking))
  assert list.length(verdict.failures) == 1
    as "the spell 7000 is in the baseline and not in the run"
  let assert [missing] = verdict.failures
  assert string_has(missing, "7000") && string_has(missing, "class 7")
    as "the message names the spell and its class"
  let extra =
    list.append(baseline, [
      Line(class_id: 1, spell4_id: 1999, result: "cast", sample: False),
    ])
  let verdict =
    gate.compare(baseline:, run: Run(seated: gate.classes, lines: extra))
  let assert [new] = verdict.failures
    as "the spell 1999 is in the run and not in the baseline"
  assert string_has(new, "1999") && string_has(new, "class 1")
    as "the message names the spell and its class"
}

/// A run that seated five classes fails, though every line it holds equals the baseline.
pub fn gate_fewer_than_six_classes_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let baseline = whole_run(result: "cast")
  let five = [1, 2, 3, 4, 5]
  let run = list.filter(baseline, fn(line) { line.class_id != 7 })
  let verdict = gate.compare(baseline:, run: Run(seated: five, lines: run))
  assert verdict.failures != [] as "a run of five classes fails"
  assert list.any(verdict.failures, fn(failure) {
    string_has(failure, "5 of 6")
  })
    as "the failure says that 5 of 6 classes were seated"
}

/// The committed baseline holds a line for the tier-1 row of each of the class's abilities and
/// one for each tier row bought above it, with class, spell id, result and the live-sample flag,
/// no Spell4 id twice in a class, and each class has a spell the real client checks. Which tier
/// rows it holds is checked by the gate part, which fails on a row the baseline lacks.
pub fn baseline_file_parses_and_holds_every_ability_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(lines) = gate.parse(text:)
    as "every line of the baseline parses"
  assert gate.render(lines:) == text
    as "the file is the lines as render writes them"
  list.each(gate.classes, fn(class_id) {
    let held = list.filter(lines, fn(line) { line.class_id == class_id })
    let held_ids = list.map(held, fn(line) { line.spell4_id })
    assert list.length(list.unique(held_ids)) == list.length(held_ids)
      as "a Spell4 id has one line in the class"
    let rows =
      spell_sweep_support.expectations(
        class_id:,
        faction_id: spell_sweep_support.gate_faction,
      )
    list.each(rows, fn(row) {
      assert list.contains(held_ids, row.spell4_id)
        as "the baseline holds the tier-1 Spell4 row of each of the class's abilities"
    })
    assert list.any(held, fn(line) { line.sample })
      as "the real client checks at least one spell of the class"
  })
}

/// The lines of the baseline the Caster-kind press changed, with the word each holds: the
/// lines that fell or changed word with the press (`51605` Obstruct Vision: its circle of 10 m
/// and the creature's hit radius of 1.0 m do not reach the creature that stands 12 m away, so it
/// finds no target; the five that were "effect" and now start a cast of their own because the
/// press struck the creature and a child or proc began).
const re_baselined = [
  #(2, 51_605, "no target"),
  #(1, 32_320, "cast"),
  #(2, 41_341, "cast"),
  #(2, 34_669, "cast"),
  #(3, 36_821, "cast"),
  #(7, 35_356, "cast"),
]

/// A line that fell from "cast" or from "effect" to "no target" fails the gate, naming the
/// class, the spell and both words, and is no note: `gate.rank` puts "no target" below both.
/// The committed baseline holds the changes the Caster-kind press made with the word each
/// now answers: Obstruct Vision 51605 (class 2) answers "no target" and a run that answers it
/// "cast" is a rise to re-baseline, not a fall; each line that was "effect" and answers "cast"
/// is held to "cast", so a run that goes back to "effect" fails as a changed answer.
pub fn a_caster_line_falling_from_effect_or_cast_to_no_target_fails_the_gate_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(["cast", "effect"], fn(was) {
    let verdict = one_spell_changes(was:, now: "no target")
    let assert [failure] = verdict.failures
      as { "a line that fell from " <> was <> " to no target is one failure" }
    assert string_has(failure, "3000")
      && string_has(failure, "class 3")
      && string_has(failure, was)
      && string_has(failure, "no target")
      && string_has(failure, "does worse")
      as {
        "the message names the spell, the class and both words: " <> failure
      }
    assert verdict.notes == [] as "a fall is not also a note"
  })
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(baseline) = gate.parse(text:) as "the baseline file parses"
  list.each(re_baselined, fn(changed) {
    let #(class_id, spell4_id, word) = changed
    let assert Ok(held) =
      list.find(baseline, fn(line) {
        line.class_id == class_id && line.spell4_id == spell4_id
      })
      as "the baseline holds the line"
    assert held.result == word
      as {
        "class "
        <> int.to_string(class_id)
        <> " spell "
        <> int.to_string(spell4_id)
        <> " is held to "
        <> word
        <> " in the baseline, not "
        <> held.result
      }
    let back = case word {
      "no target" -> "cast"
      _ -> "effect"
    }
    let run =
      list.map(baseline, fn(line) {
        case line.class_id == class_id && line.spell4_id == spell4_id {
          True -> Line(..line, result: back)
          False -> line
        }
      })
    let verdict =
      gate.compare(baseline:, run: Run(seated: gate.classes, lines: run))
    case word {
      "no target" -> {
        assert verdict.failures == []
          as "a run that answers the line better than the baseline does not fail"
        assert list.length(verdict.notes) == 1
          as "it is one line to re-baseline"
      }
      _ -> {
        let assert [failure] = verdict.failures
          as "a run that goes back to the old word is one failure"
        assert string_has(failure, "answers differently")
          && string_has(failure, int.to_string(spell4_id))
          as { "the message says the answer changed: " <> failure }
      }
    }
  })
}

/// A line the baseline holds as `unplanned` that the run now answers is a note and no failure,
/// because the plan now holds the spell or the server answers it; a line that was answered and is
/// now `unplanned` fails, because a spell a player had is gone from the plans. Each is judged on
/// one spell.
pub fn a_baseline_unplanned_line_that_becomes_planned_is_a_note_and_the_reverse_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let planned_now = one_spell_changes(was: "unplanned", now: "refused 51")
  assert planned_now.failures == []
    as "an unplanned spell that is now planned and refused 51 does not fail"
  let assert [note] = planned_now.notes
    as "it is one note that says to re-baseline"
  assert string_has(note, "3000") && string_has(note, "refused 51")
    as "the note names the spell and the new word"
  let cast_now = one_spell_changes(was: "unplanned", now: "cast")
  assert cast_now.failures == [] && list.length(cast_now.notes) == 1
    as "an unplanned spell that now casts is a note"
  let lost = one_spell_changes(was: "cast", now: "unplanned")
  let assert [failure] = lost.failures
    as "a spell that cast and is now unplanned is one failure"
  assert string_has(failure, "3000")
    && string_has(failure, "cast")
    && string_has(failure, "unplanned")
    as "the message names the spell and both words"
  let refused_lost = one_spell_changes(was: "refused 51", now: "unplanned")
  assert list.length(refused_lost.failures) == 1
    as "a refused spell that is now unplanned fails too, because the baseline's refusal was a planned one"
  let same = one_spell_changes(was: "unplanned", now: "unplanned")
  assert same == sweep_gate.Verdict(failures: [], notes: [])
    as "an unplanned spell that stays unplanned is nothing to say"
}
