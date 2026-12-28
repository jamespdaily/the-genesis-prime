//// How a run of the sweep is held to the committed baseline: a spell whose result is not the
//// baseline's and not a rise in rank fails, one that rises is a line to re-baseline, and a run
//// that is not whole (a missing spell, a new one, fewer than six classes) fails. A spell that
//// falls short fails too, unless its baseline line gives the cause: it does nothing to any
//// unit, or misses a part its rows call for (`bots/spell_sweep/must_reach`). A line with a
//// cause fails once its spell no longer falls short, so the causes cannot go stale.
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

import bots/spell_sweep/answer.{type Part}
import bots/spell_sweep/must_reach.{type CalledFor}
import bots/sweep_gate.{type BadLine, type Verdict, BadLine, Verdict}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/string

/// One line of the baseline: the class, the row's Spell4 id, what the server answered with its
/// first go (`answer.word`), whom the press reached (`answer.baseline_word`, the result word),
/// whether the press was made again after a refusal for Actuators, whether the real client
/// checks the spell by sight and, on a baseline line, why the spell falls short (a run's lines
/// hold no cause).
pub type Line {
  Line(
    class_id: Int,
    spell4_id: Int,
    first_go: String,
    result: String,
    pressed_again: Bool,
    sample: Bool,
    cause: Option(String),
  )
}

/// A run: the classes it seated, the line of each ability it listed and what each line's spell
/// has to reach, by its Spell4 id.
pub type Run {
  Run(seated: List(Int), lines: List(Line), expected: Dict(Int, CalledFor))
}

/// The classes the sweep seats, the client's Class ids.
pub const classes = [1, 2, 3, 4, 5, 7]

/// The text of a file that holds a line of the table on each of its lines: the class, the row's
/// Spell4 id, the first go's word, the result word, `again` when the press was made again, else
/// `-`, `sample` when the real client checks the spell, else `-`, and the cause, else `-`,
/// separated by tabs.
pub fn render(lines lines: List(Line)) -> String {
  list.map(lines, fn(line) {
    string.join(
      [
        int.to_string(line.class_id),
        int.to_string(line.spell4_id),
        line.first_go,
        line.result,
        flag_word(set: line.pressed_again, word: again_word),
        flag_word(set: line.sample, word: sample_word),
        option.unwrap(line.cause, "-"),
      ],
      "\t",
    )
    <> "\n"
  })
  |> string.concat
}

const again_word = "again"

const sample_word = "sample"

/// The column of a yes-or-no field: its word, else `-`.
fn flag_word(set set: Bool, word word: String) -> String {
  use <- bool.guard(set, word)
  "-"
}

/// The yes or no a column holds, or `Error(Nil)` for anything else.
fn flag_of(column column: String, word word: String) -> Result(Bool, Nil) {
  case column {
    "-" -> Ok(False)
    _ if column == word -> Ok(True)
    _ -> Error(Nil)
  }
}

/// The lines of a baseline file, or the first line that does not parse.
pub fn parse(text text: String) -> Result(List(Line), BadLine) {
  string.split(text, "\n")
  |> list.filter(fn(line) { line != "" })
  |> list.try_map(fn(line) {
    case string.split(line, "\t") {
      [class_id, spell4_id, first_go, result, again, sample, cause]
        if first_go != "" && result != "" && cause != ""
      ->
        case
          int.parse(class_id),
          int.parse(spell4_id),
          flag_of(column: again, word: again_word),
          flag_of(column: sample, word: sample_word)
        {
          Ok(class_id), Ok(spell4_id), Ok(pressed_again), Ok(sample) ->
            Ok(Line(
              class_id:,
              spell4_id:,
              first_go:,
              result:,
              pressed_again:,
              sample:,
              cause: cause_of(column: cause),
            ))
          _, _, _, _ -> Error(BadLine(line:))
        }
      _ -> Error(BadLine(line:))
    }
  })
}

/// The cause a column holds: none for `-`, else its sentence.
fn cause_of(column column: String) -> Option(String) {
  case column {
    "-" -> None
    _ -> Some(column)
  }
}

/// The word of a row the plans leave out whose press the server refuses as an unknown spell
/// (4), or at a tier above 1 does not cast: the baseline holds the row and the plans' choice
/// not to build it. A row that becomes planned is a rise (a note); one that becomes unplanned is
/// a fall (a failure).
pub const unplanned_word = "unplanned"

/// How far an answer word goes (`answer.word`, the first go's): a spell the plans leave out is
/// -1, a refusal or no answer is 0, a press that found no target 1, a cast or an effect 2.
pub fn rank(result result: String) -> Int {
  case result {
    word if word == unplanned_word -> -1
    "cast" | "effect" -> 2
    "no target" -> 1
    _ -> 0
  }
}

/// How one word of a line stands against the baseline's.
type Change {
  Same
  Better
  Differs
  Worse
}

fn by_rank(was was: Int, now now: Int) -> Change {
  case int.compare(now, was) {
    order.Lt -> Worse
    order.Eq -> Differs
    order.Gt -> Better
  }
}

fn first_go_change(was was: String, now now: String) -> Change {
  use <- bool.guard(was == now, Same)
  by_rank(was: rank(was), now: rank(now))
}

/// Between two reaches, one that lacks a part the baseline's holds is worse, whatever it has
/// gained. Else a reach is above a word that is none.
fn result_change(was was: String, now now: String) -> Change {
  use <- bool.guard(was == now, Same)
  case answer.parts_of(was), answer.parts_of(now) {
    Ok(held), Ok(reached) ->
      case list.all(held, list.contains(reached, _)) {
        True -> Better
        False -> Worse
      }
    _, _ -> by_rank(was: result_rank(was), now: result_rank(now))
  }
}

/// A result word that is no reach ranks as an unplanned line or 0, "nothing" 1 and any reach 2.
fn result_rank(word word: String) -> Int {
  case answer.parts_of(word) {
    Ok([]) -> 1
    Ok([_, ..]) -> 2
    Error(Nil) -> int.min(rank(word), 0)
  }
}

/// A run held to the baseline. A line's first go and its result are each judged, and a spell
/// fails, naming its class, its Spell4 id and both lines' words, when either is worse or is
/// another word of the same rank (a refusal that became another refusal or silence), which a
/// player would meet; else a rise of either is a note that says to re-baseline. A press made
/// again after a refusal for Actuators is a note, and fails until the baseline says so. A spell
/// the baseline or the run lacks fails, and so does a run that seated fewer than the six
/// classes. A line that falls short fails though the baseline says the same, unless the
/// baseline gives its cause; a line with a cause fails when its spell no longer falls short,
/// and a line the run holds no expectation of fails. Each cause is noted once with the number
/// of casts the baseline gives it, and each reason a spell calls for no unit with the number
/// of the run's casts that have it.
pub fn compare(baseline baseline: List(Line), run run: Run) -> Verdict {
  let seated = list.filter(classes, list.contains(run.seated, _))
  let not_seated = case list.length(seated) == list.length(classes) {
    True -> []
    False -> [
      int.to_string(list.length(seated))
      <> " of "
      <> int.to_string(list.length(classes))
      <> " classes were seated",
    ]
  }
  let verdict =
    sweep_gate.compare(
      baseline:,
      run: run.lines,
      whole: not_seated,
      key: fn(line: Line) { #(line.class_id, line.spell4_id) },
      compared: fn(_) { True },
      judge: fn(was, now) {
        judge(was:, now:, called: dict.get(run.expected, now.spell4_id))
      },
      run_lacks: fn(was) { lacks(was, "the run lacks it") },
      baseline_lacks: fn(now) { lacks(now, "the baseline lacks it") },
    )
  Verdict(
    ..verdict,
    notes: list.flatten([
      verdict.notes,
      cause_notes(baseline:),
      reason_notes(run:),
    ]),
  )
}

/// Each cause the baseline gives, once, in the order it first stands, with its number of casts.
fn cause_notes(baseline baseline: List(Line)) -> List(String) {
  let causes =
    list.filter_map(baseline, fn(line) { option.to_result(line.cause, Nil) })
  list.map(list.unique(causes), fn(cause) {
    "falls short, casts: "
    <> int.to_string(list.count(causes, fn(other) { other == cause }))
    <> ", cause: "
    <> cause
  })
}

/// Each reason a spell of the run calls for no unit, with its number of casts, leaving out
/// those that were refused or had no go: nothing judges their reach.
fn reason_notes(run run: Run) -> List(String) {
  let nobody =
    list.filter_map(run.lines, fn(line) {
      case
        dict.get(run.expected, line.spell4_id),
        answer.parts_of(line.result)
      {
        Ok(must_reach.Nobody(why:)), Ok(_) -> Ok(why)
        Ok(must_reach.Nobody(..)), Error(Nil)
        | Ok(must_reach.Parts(..)), _
        | Error(Nil), _
        -> Error(Nil)
      }
    })
  list.filter_map(must_reach.reasons, fn(why) {
    case list.count(nobody, fn(other) { other == why }) {
      0 -> Error(Nil)
      casts ->
        Ok(
          "calls for no unit, casts: "
          <> int.to_string(casts)
          <> ", reason: "
          <> must_reach.describe_why(why:),
        )
    }
  })
}

fn lacks(line line: Line, why why: String) -> String {
  "class "
  <> int.to_string(line.class_id)
  <> " spell "
  <> int.to_string(line.spell4_id)
  <> ": "
  <> why
}

fn judge(
  was was: Line,
  now now: Line,
  called called: Result(CalledFor, Nil),
) -> Verdict {
  let words = judge_cause(words: judge_words(was:, now:), was:, now:, called:)
  let again = judge_again(was:, now:)
  Verdict(
    failures: list.append(words.failures, again.failures),
    notes: list.append(words.notes, again.notes),
  )
}

/// Whether a result word is a press that did nothing to any unit: it went and reached nothing,
/// or it was not refused and had no go.
fn does_nothing(result result: String) -> Bool {
  case result {
    "confirmed" | "started" | "none" -> True
    _ -> answer.parts_of(result) == Ok([])
  }
}

/// The parts the spell calls for that a result word does not name. A word that is no reach (a
/// refusal, a press with no go) is not judged by its parts.
fn missed(result result: String, called called: CalledFor) -> List(Part) {
  case called, answer.parts_of(result) {
    must_reach.Parts(parts:), Ok(reached) ->
      list.filter(parts, fn(part) { !list.contains(reached, part) })
    must_reach.Parts(..), Error(Nil) | must_reach.Nobody(..), _ -> []
  }
}

/// The verdict on a line's words, held to the baseline's cause and to what its spell calls for:
/// a run that falls short with no cause fails, and so does one that no longer falls short where
/// a cause is given, or that holds no expectation of the line. A change of words that already
/// fails says it alone.
fn judge_cause(
  words words: Verdict,
  was was: Line,
  now now: Line,
  called called: Result(CalledFor, Nil),
) -> Verdict {
  use <- bool.guard(words.failures != [], words)
  let failed = fn(what) { Verdict([changed(was:, now:, what:)], []) }
  case called {
    Error(Nil) -> failed("the run holds no expectation of it")
    Ok(called) ->
      case
        was.cause,
        missed(result: now.result, called:),
        does_nothing(now.result)
      {
        None, [_, ..] as parts, _ ->
          failed(
            "it misses " <> answer.parts_word(parts:) <> " and has no cause",
          )
        None, [], True -> failed("it does nothing and has no cause")
        Some(_), [], False -> failed("it works now, take its cause out")
        None, [], False | Some(_), [_, ..], _ | Some(_), [], True -> words
      }
  }
}

/// What is said of a line, with both lines' words.
fn changed(was was: Line, now now: Line, what what: String) -> String {
  lacks(
    now,
    what <> " (baseline: " <> held(was) <> "; run: " <> held(now) <> ")",
  )
}

/// A line's two words as a message holds them.
fn held(line line: Line) -> String {
  line.first_go <> ", " <> line.result
}

fn judge_words(was was: Line, now now: Line) -> Verdict {
  let changes = [
    first_go_change(was: was.first_go, now: now.first_go),
    result_change(was: was.result, now: now.result),
  ]
  let named = fn(what) { changed(was:, now:, what:) }
  let has = list.contains(changes, _)
  case has(Worse), has(Differs), has(Better) {
    True, _, _ -> Verdict([named("it does worse")], [])
    False, True, _ -> Verdict([named("it answers differently")], [])
    False, False, True ->
      Verdict([], [named("it does better, re-baseline to " <> held(now))])
    False, False, False -> Verdict([], [])
  }
}

fn judge_again(was was: Line, now now: Line) -> Verdict {
  let pressed_again = lacks(now, "pressed again after a refusal for Actuators")
  case was.pressed_again, now.pressed_again {
    False, False -> Verdict([], [])
    True, True -> Verdict([], [pressed_again])
    False, True ->
      Verdict(
        [
          lacks(
            now,
            "it is pressed again for Actuators, which the baseline does not name",
          ),
        ],
        [pressed_again],
      )
    True, False ->
      Verdict([], [lacks(now, "it is not pressed again now, re-baseline")])
  }
}
