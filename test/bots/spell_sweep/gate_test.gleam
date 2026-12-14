//// How a run of the sweep is held to the committed baseline: a spell that does worse than
//// the baseline fails, one that does better is a line to re-baseline, and a run that is
//// not whole (a missing spell, a new one, fewer than six classes) fails.

import bots/sitting_bot/ability.{Known}
import bots/spell_sweep/expect
import bots/spell_sweep/gate.{type Line, Line, Run}
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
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
  assert verdict == gate.Verdict(failures: [], notes: [])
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

/// The committed baseline holds one line for each of the 168 abilities (28 for each of the
/// 6 classes) with class, spell id, result and the live-sample flag, and each class has a
/// spell the real client checks.
pub fn baseline_file_parses_and_holds_every_ability_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(lines) = gate.parse(text:)
    as "every line of the baseline parses"
  assert list.length(lines) == 168
    as "168 abilities: 28 for each of the 6 classes"
  assert gate.render(lines:) == text
    as "the file is the lines as render writes them"
  let tables = client_tables.shared()
  let assert Ok(names) = ability.spell_names_in(tables:)
  let known = Known(tables:, language: names.language)
  list.each(gate.classes, fn(class_id) {
    let held = list.filter(lines, fn(line) { line.class_id == class_id })
    assert list.length(held) == 28 as "28 lines for the class"
    let assert Ok(rows) =
      expect.of_choices(
        tables:,
        choices: ability.class_choices(known:, class_id:, faction_id: 166),
      )
    assert list.sort(
        list.map(held, fn(line) { line.spell4_id }),
        by: int.compare,
      )
      == list.sort(list.map(rows, fn(row) { row.spell4_id }), by: int.compare)
      as "the baseline's spells are the tier-1 Spell4 rows of the class's abilities"
    assert list.any(held, fn(line) { line.sample })
      as "the real client checks at least one spell of the class"
  })
}
