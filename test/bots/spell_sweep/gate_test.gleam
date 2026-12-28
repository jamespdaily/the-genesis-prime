//// How a run of the sweep is held to the committed baseline: a spell whose result is not the
//// baseline's and not a rise in rank fails, one that rises is a line to re-baseline, and a run
//// that is not whole (a missing spell, a new one, fewer than six classes) fails.

import bots/spell_sweep/answer.{Ally, Foe, Self, Summon}
import bots/spell_sweep/gate.{type Line, Line, Run}
import bots/spell_sweep/must_reach
import bots/sweep_gate
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import simplifile
import support/client_tables
import support/spell_sweep_support
import tools/owned_test
import unitest

const baseline_file = "test/fixture/spell_sweep/baseline.tsv"

/// A line whose first go went with rows and that was pressed once.
fn line(
  class_id class_id: Int,
  spell4_id spell4_id: Int,
  result result: String,
  sample sample: Bool,
) -> Line {
  Line(
    class_id:,
    spell4_id:,
    first_go: "cast",
    result:,
    pressed_again: False,
    sample:,
    cause: None,
  )
}

fn whole_run(result result: String) -> List(Line) {
  list.flat_map(gate.classes, fn(class_id) {
    [
      line(class_id:, spell4_id: class_id * 1000, result:, sample: False),
      line(
        class_id:,
        spell4_id: class_id * 1000 + 1,
        result: "foe",
        sample: True,
      ),
    ]
  })
}

/// A run that calls for nothing of any line.
fn run_of(seated seated: List(Int), lines lines: List(Line)) -> gate.Run {
  Run(
    seated:,
    lines:,
    expected: list.map(lines, fn(line) {
      #(line.spell4_id, must_reach.Parts(parts: []))
    })
      |> dict.from_list,
  )
}

/// The verdict where the baseline holds spell 3000 of class 3 with `was` and `cause`, the run
/// with `now`, and the spell calls for `parts`.
fn reach_verdict(
  was was: String,
  cause cause: Option(String),
  now now: String,
  parts parts: List(answer.Part),
) -> sweep_gate.Verdict {
  one_line_held_to(
    was: with_cause(result: was, cause:),
    now: fn(line) { Line(..line, result: now, cause: None) },
    called: must_reach.Parts(parts:),
  )
}

fn string_has(text text: String, part part: String) -> Bool {
  string.contains(text, part)
}

/// A run equal to the baseline passes with nothing to say.
pub fn gate_equal_run_passes_test() -> Nil {
  use <- owned_test.run(10_000)
  let lines = whole_run(result: "foe")
  let verdict =
    gate.compare(baseline: lines, run: run_of(seated: gate.classes, lines:))
  assert verdict == sweep_gate.Verdict(failures: [], notes: [])
    as "nothing changed, so nothing fails and nothing is noted"
}

/// A spell that was "foe" in the baseline and is "refused 15" now fails, and the message
/// names the class, the spell id and both results.
pub fn gate_cast_to_refused_fails_naming_spell_test() -> Nil {
  use <- owned_test.run(10_000)
  let baseline = whole_run(result: "foe")
  let run =
    list.map(baseline, fn(line) {
      case line.class_id == 3 && line.spell4_id == 3000 {
        True -> Line(..line, result: "refused 15")
        False -> line
      }
    })
  let verdict =
    gate.compare(baseline:, run: run_of(seated: gate.classes, lines: run))
  let assert [failure] = verdict.failures
    as "one spell did worse, so one failure"
  assert string_has(failure, "class 3") as "the message names the class"
  assert string_has(failure, "3000") as "the message names the spell id"
  assert string_has(failure, "foe") && string_has(failure, "refused 15")
    as "the message names both results"
}

/// A spell that was "refused 15" in the baseline and is "foe" now never fails, and the run
/// prints the line to put in the baseline.
pub fn gate_refused_to_cast_passes_with_rebaseline_line_test() -> Nil {
  use <- owned_test.run(10_000)
  let baseline = whole_run(result: "refused 15")
  let run = whole_run(result: "foe")
  let verdict =
    gate.compare(baseline:, run: run_of(seated: gate.classes, lines: run))
  assert verdict.failures == [] as "an improvement never fails"
  assert list.length(verdict.notes) == 6
    as "one re-baseline line for each of the six spells that improved"
  let assert Ok(note) = list.first(verdict.notes)
  assert string_has(note, "re-baseline") && string_has(note, "foe")
    as "the note says to re-baseline and names the new result"
}

/// The baseline with the spell 3000 of class 3 answering `was`, and the run with it answering
/// `now`: the verdict of the gate on that one change.
fn one_spell_changes(was was: String, now now: String) -> sweep_gate.Verdict {
  one_line_changes(was: fn(line) { Line(..line, result: was) }, now: fn(line) {
    Line(..line, result: now)
  })
}

/// The verdict of the gate where the line of the spell 3000 of class 3 is what `was` makes of
/// it in the baseline and what `now` makes of that in the run.
fn one_line_changes(
  was was: fn(Line) -> Line,
  now now: fn(Line) -> Line,
) -> sweep_gate.Verdict {
  one_line_held_to(was:, now:, called: must_reach.Parts(parts: []))
}

/// The verdict of `one_line_changes` where spell 3000 calls for `called`.
fn one_line_held_to(
  was was: fn(Line) -> Line,
  now now: fn(Line) -> Line,
  called called: must_reach.CalledFor,
) -> sweep_gate.Verdict {
  let changed = fn(lines: List(Line), change) {
    list.map(lines, fn(line: Line) {
      case line.spell4_id == 3000 {
        True -> change(line)
        False -> line
      }
    })
  }
  let baseline = changed(whole_run(result: "foe"), was)
  let run = changed(baseline, now)
  let held = run_of(seated: gate.classes, lines: run)
  gate.compare(
    baseline:,
    run: Run(..held, expected: dict.insert(held.expected, 3000, called)),
  )
}

/// A line holds the first go's word beside whom the press reached, and the gate judges both:
/// a lost first go fails though a later go, child or tick still reaches the unit, and so does a
/// lost part of the reach though the first go is as it was.
pub fn the_gate_judges_the_first_go_and_the_reach_of_a_line_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = fn(words: #(String, String)) {
    fn(line) { Line(..line, first_go: words.0, result: words.1) }
  }
  list.each(
    [
      #("the first go lost", #("cast", "foe"), #("no target", "foe"), 1, 0),
      #("the reach lost", #("cast", "foe"), #("cast", "nothing"), 1, 0),
      #(
        "one part of the reach lost",
        #("cast", "foe+self"),
        #("cast", "foe"),
        1,
        0,
      ),
      #("both lost", #("cast", "foe"), #("refused 51", "refused 51"), 1, 0),
      #("both kept", #("cast", "foe"), #("cast", "foe"), 0, 0),
      #("the first go gained", #("no target", "foe"), #("cast", "foe"), 0, 1),
      #(
        "a part of the reach gained",
        #("cast", "foe"),
        #("cast", "foe+self"),
        0,
        1,
      ),
    ],
    fn(row) {
      let #(what, was, now, failures, notes) = row
      let verdict = one_line_changes(was: held(was), now: held(now))
      assert list.length(verdict.failures) == failures
        && list.length(verdict.notes) == notes
        as { what <> ": " <> string.inspect(verdict) }
      list.each(list.append(verdict.failures, verdict.notes), fn(said) {
        assert string_has(said, "3000")
          && string_has(said, now.0)
          && string_has(said, now.1)
          as { "the message names the spell and both words: " <> said }
      })
    },
  )
}

/// A press made again after a refusal for Actuators is a note that names the spell, and fails
/// until the baseline holds that the spell is pressed again.
pub fn a_press_made_again_is_a_note_and_fails_until_the_baseline_names_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = fn(pressed_again) { fn(line) { Line(..line, pressed_again:) } }
  list.each(
    [
      #("not named by the baseline", False, True, 1, 1),
      #("named by the baseline", True, True, 0, 1),
      #("named and pressed once now", True, False, 0, 1),
      #("pressed once", False, False, 0, 0),
    ],
    fn(row) {
      let #(what, was, now, failures, notes) = row
      let verdict = one_line_changes(was: held(was), now: held(now))
      assert list.length(verdict.failures) == failures
        && list.length(verdict.notes) == notes
        as { what <> ": " <> string.inspect(verdict) }
      list.each(list.append(verdict.failures, verdict.notes), fn(said) {
        assert string_has(said, "3000") && string_has(said, "again")
          as { "the message names the spell: " <> said }
      })
    },
  )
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
      #("self", "foe"),
      #("summon", "ally"),
      #("foe+self", "foe"),
      // Doing nothing fails with no cause, though "nothing" ranks above a refusal.
      #("refused 51", "nothing"),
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
      #("self", "foe+self"),
      #("summon", "self+summon"),
      #("foe", "foe+ally"),
      #("ally", "foe+ally"),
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
  let baseline = whole_run(result: "foe")
  let lacking = list.filter(baseline, fn(line) { line.spell4_id != 7000 })
  let verdict =
    gate.compare(baseline:, run: run_of(seated: gate.classes, lines: lacking))
  assert list.length(verdict.failures) == 1
    as "the spell 7000 is in the baseline and not in the run"
  let assert [missing] = verdict.failures
  assert string_has(missing, "7000") && string_has(missing, "class 7")
    as "the message names the spell and its class"
  let extra =
    list.append(baseline, [
      line(class_id: 1, spell4_id: 1999, result: "foe", sample: False),
    ])
  let verdict =
    gate.compare(baseline:, run: run_of(seated: gate.classes, lines: extra))
  let assert [new] = verdict.failures
    as "the spell 1999 is in the run and not in the baseline"
  assert string_has(new, "1999") && string_has(new, "class 1")
    as "the message names the spell and its class"
}

/// A run that seated five classes fails, though every line it holds equals the baseline.
pub fn gate_fewer_than_six_classes_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let baseline = whole_run(result: "foe")
  let five = [1, 2, 3, 4, 5]
  let run = list.filter(baseline, fn(line) { line.class_id != 7 })
  let verdict = gate.compare(baseline:, run: run_of(seated: five, lines: run))
  assert verdict.failures != [] as "a run of five classes fails"
  assert list.any(verdict.failures, fn(failure) {
    string_has(failure, "5 of 6")
  })
    as "the failure says that 5 of 6 classes were seated"
}

/// The line of spell 3000 of class 3 with this result and this cause, else as `whole_run` has it.
fn with_cause(
  result result: String,
  cause cause: Option(String),
) -> fn(Line) -> Line {
  fn(line) { Line(..line, result:, cause:) }
}

/// A line that does nothing to any unit fails, also when the baseline says the same, until the
/// baseline line gives its cause. A refusal and an unplanned line need none.
pub fn a_line_that_does_nothing_fails_until_the_baseline_gives_its_cause_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #("nothing with no cause", "nothing", None, "nothing", 1),
      #("confirmed with no cause", "confirmed", None, "confirmed", 1),
      #("started with no cause", "started", None, "started", 1),
      #("no answer with no cause", "none", None, "none", 1),
      #("nothing with a cause", "nothing", Some("a cause"), "nothing", 0),
      #("a lost effect", "foe", None, "nothing", 1),
      #("a refusal", "refused 51", None, "refused 51", 0),
      #("an unplanned line", "unplanned", None, "unplanned", 0),
    ],
    fn(row) {
      let #(what, was, cause, now, failures) = row
      let verdict =
        one_line_changes(was: with_cause(result: was, cause:), now: fn(line) {
          Line(..line, result: now, cause: None)
        })
      assert list.length(verdict.failures) == failures
        as { what <> ": " <> string.inspect(verdict) }
      list.each(verdict.failures, fn(failure) {
        assert string_has(failure, "class 3")
          && string_has(failure, "3000")
          && string_has(failure, now)
          as { "the message names the spell and the word: " <> failure }
      })
    },
  )
}

/// A line that misses a part its spell's rows call for fails, naming the spell and the parts,
/// until the baseline gives its cause. A refusal and an unplanned line are not judged by parts.
pub fn a_line_that_misses_a_part_its_rows_call_for_fails_until_the_baseline_gives_its_cause_test() -> Nil {
  use <- owned_test.run(10_000)
  let cause = Some("a cause")
  list.each(
    [
      #("self", None, [Foe, Self], Some("misses foe")),
      #("foe+self", None, [Self, Summon], Some("misses summon")),
      #("self", None, [Foe, Ally, Self], Some("misses foe+ally")),
      #("self", cause, [Foe, Self], None),
      #("foe+self", cause, [Self, Summon], None),
      #("foe", None, [Foe], None),
      #("foe+self", None, [Foe], None),
      #("refused 51", None, [Foe], None),
      #("unplanned", None, [Foe], None),
    ],
    fn(row) {
      let #(word, cause, parts, failure) = row
      let verdict = reach_verdict(was: word, cause:, now: word, parts:)
      let what = word <> " for " <> answer.parts_word(parts:)
      case failure {
        None -> {
          assert verdict.failures == []
            as { what <> ": " <> string.inspect(verdict) }
        }
        Some(named) -> {
          let assert [said] = verdict.failures
            as { what <> ": " <> string.inspect(verdict) }
          assert string_has(said, "3000") && string_has(said, named)
            as { "the message names the spell and the parts: " <> said }
        }
      }
    },
  )
}

/// A listed line that now reaches a unit fails, so the list cannot go stale, and one that is now
/// refused or unplanned fails as a worse result does.
pub fn a_line_with_a_cause_fails_when_it_works_or_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(["foe", "self", "refused 51", "unplanned"], fn(now) {
    let verdict =
      one_line_changes(
        was: with_cause(result: "nothing", cause: Some("a cause")),
        now: fn(line) { Line(..line, result: now, cause: None) },
      )
    let assert [failure] = verdict.failures
      as {
        "nothing to " <> now <> " is one failure: " <> string.inspect(verdict)
      }
    assert string_has(failure, "3000") && string_has(failure, now)
      as { "the message names the spell and the word: " <> failure }
  })
  let cause = Some("a cause")
  let called = [Foe, Ally, Self]
  let meets = reach_verdict(was: "self", cause:, now: "self", parts: [Self])
  let assert [failure] = meets.failures
    as { "a line that meets its rows: " <> string.inspect(meets) }
  assert string_has(failure, "take its cause out")
    as { "the message says to take the cause out: " <> failure }
  let gains = reach_verdict(was: "self", cause:, now: "foe+self", parts: called)
  assert gains.failures == []
    as { "a line that gains a part and misses one: " <> string.inspect(gains) }
  assert list.any(gains.notes, string_has(_, "re-baseline"))
    as { "it says to re-baseline: " <> string.inspect(gains) }
  let loses = reach_verdict(was: "foe+self", cause:, now: "self", parts: called)
  let assert [failure] = loses.failures
    as { "a line that loses a part fails once: " <> string.inspect(loses) }
  assert string_has(failure, "does worse")
    as { "the message says it does worse: " <> failure }
}

/// A run's line the run holds no expectation of fails, with a cause and without one.
pub fn a_run_line_with_no_expectation_fails_the_gate_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([#("foe", None), #("nothing", Some("a cause"))], fn(row) {
    let #(word, cause) = row
    let lines =
      list.map(whole_run(result: "foe"), fn(line) {
        case line.spell4_id == 3000 {
          True -> Line(..line, result: word, cause:)
          False -> line
        }
      })
    let run = run_of(seated: gate.classes, lines:)
    let verdict =
      gate.compare(
        baseline: lines,
        run: Run(..run, expected: dict.delete(run.expected, 3000)),
      )
    let assert [failure] = verdict.failures
      as { word <> ": " <> string.inspect(verdict) }
    assert string_has(failure, "3000") && string_has(failure, "expectation")
      as { "the message names the spell and what is missing: " <> failure }
  })
}

/// The gate notes each cause the baseline gives once, with the number of casts that have it,
/// and each reason a spell calls for no unit with its number of casts, not counting a refused one.
pub fn the_gate_notes_each_cause_once_with_its_number_of_casts_test() -> Nil {
  use <- owned_test.run(10_000)
  let causes = fn(line: Line) {
    case line.spell4_id {
      1000 | 2000 ->
        Line(..line, result: "nothing", cause: Some("the first cause"))
      3000 -> Line(..line, result: "nothing", cause: Some("the second cause"))
      4000 -> Line(..line, result: "refused 15")
      _ -> line
    }
  }
  let baseline = list.map(whole_run(result: "foe"), causes)
  let run = list.map(baseline, fn(line) { Line(..line, cause: None) })
  let nobody =
    dict.from_list([
      #(1000, must_reach.Nobody(why: must_reach.OnlyGated)),
      #(2000, must_reach.Nobody(why: must_reach.OnlyGated)),
      #(3000, must_reach.Nobody(why: must_reach.OnlyResource)),
      #(4000, must_reach.Nobody(why: must_reach.OnlyGated)),
    ])
  let held = run_of(seated: gate.classes, lines: run)
  let verdict =
    gate.compare(
      baseline:,
      run: Run(..held, expected: dict.merge(held.expected, nobody)),
    )
  assert verdict.failures == [] as string.inspect(verdict.failures)
  let assert [first, second, gated, resource] = verdict.notes
    as {
      "one note for each cause and each reason: "
      <> string.inspect(verdict.notes)
    }
  assert string_has(gated, "gated") && string_has(gated, "2")
    as { "two casts have only gated rows: " <> gated }
  assert string_has(resource, "resource") && string_has(resource, "1")
    as { "one cast has only a resource: " <> resource }
  assert string_has(first, "the first cause") && string_has(first, "2")
    as { "the first cause has two casts: " <> first }
  assert string_has(second, "the second cause") && string_has(second, "1")
    as { "the second cause has one cast: " <> second }
  let without = whole_run(result: "foe")
  assert gate.compare(
      baseline: without,
      run: run_of(seated: gate.classes, lines: without),
    ).notes
    == []
    as "no cause gives no note"
}

/// The last column of a line is its cause, else `-`: an empty one and a line without the column
/// do not parse.
pub fn a_baseline_line_with_an_empty_cause_or_a_missing_column_does_not_parse_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = "1\t1000\tcast\tnothing\t-\t-"
  list.each(
    [#("an empty cause", held <> "\t"), #("a missing column", held)],
    fn(row) {
      let #(what, text) = row
      assert gate.parse(text:) == Error(sweep_gate.BadLine(line: text))
        as { what <> " does not parse" }
    },
  )
  let assert Ok([none]) = gate.parse(text: held <> "\t-\n")
    as "a line with no cause parses"
  assert none.cause == None as "`-` is no cause"
  let assert Ok([given]) = gate.parse(text: held <> "\ta cause\n")
    as "a line with a cause parses"
  assert given.cause == Some("a cause") as "the column holds the sentence"
  assert gate.render(lines: [none, given])
    == held <> "\t-\n" <> held <> "\ta cause\n"
    as "render writes the column back"
}

/// The committed baseline gives a cause on each line that falls short of what its spell's
/// rows call for, and on no other line.
pub fn each_baseline_line_reaches_what_its_rows_call_for_or_gives_its_cause_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(lines) = gate.parse(text:) as "the baseline file parses"
  let run = list.map(lines, fn(line) { Line(..line, cause: None) })
  let verdict =
    gate.compare(
      baseline: lines,
      run: Run(
        seated: gate.classes,
        lines: run,
        expected: spell_sweep_support.expected_of(lines:),
      ),
    )
  assert verdict.failures == [] as string.join(verdict.failures, "\n")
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

/// Lines of the baseline whose Caster-kind press once reached nobody or started no cast, with
/// the word each holds.
const caster_lines = [
  #(2, 51_605, "foe"),
  #(1, 32_320, "foe+self"),
  #(2, 41_341, "foe+self"),
  #(2, 34_669, "foe+self"),
  #(3, 36_821, "foe+ally+self"),
  #(7, 35_356, "foe+self"),
]

/// The committed baseline holds each of the caster lines to the reach the Caster-kind press
/// gives it, and a run that reaches nothing with one fails the gate.
pub fn a_caster_line_that_reaches_nothing_fails_the_gate_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(lines) = gate.parse(text:) as "the baseline file parses"
  // A line with a cause holds only against what its spell calls for, which test
  // `each_baseline_line_reaches_what_its_rows_call_for_or_gives_its_cause_test` reads.
  let baseline = list.filter(lines, fn(line) { line.cause == None })
  list.each(caster_lines, fn(held_to) {
    let #(class_id, spell4_id, word) = held_to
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
    let run =
      list.map(baseline, fn(line) {
        case line.class_id == class_id && line.spell4_id == spell4_id {
          True -> Line(..line, result: "nothing")
          False -> line
        }
      })
    let assert [failure] =
      gate.compare(baseline:, run: run_of(seated: gate.classes, lines: run)).failures
      as "a run that reaches nothing with the line is one failure"
    assert string_has(failure, "does worse")
      && string_has(failure, int.to_string(spell4_id))
      as { "the message says the line did worse: " <> failure }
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
  let cast_now = one_spell_changes(was: "unplanned", now: "foe")
  assert cast_now.failures == [] && list.length(cast_now.notes) == 1
    as "an unplanned spell that now reaches the foe is a note"
  let lost = one_spell_changes(was: "foe", now: "unplanned")
  let assert [failure] = lost.failures
    as "a spell that reached the foe and is now unplanned is one failure"
  assert string_has(failure, "3000")
    && string_has(failure, "foe")
    && string_has(failure, "unplanned")
    as "the message names the spell and both words"
  let refused_lost = one_spell_changes(was: "refused 51", now: "unplanned")
  assert list.length(refused_lost.failures) == 1
    as "a refused spell that is now unplanned fails too, because the baseline's refusal was a planned one"
  let same = one_spell_changes(was: "unplanned", now: "unplanned")
  assert same == sweep_gate.Verdict(failures: [], notes: [])
    as "an unplanned spell that stays unplanned is nothing to say"
}
