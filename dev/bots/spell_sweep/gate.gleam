//// How a run of the sweep is held to the committed baseline: a spell whose result is not the
//// baseline's and not a rise in rank fails, one that rises is a line to re-baseline, and a run
//// that is not whole (a missing spell, a new one, fewer than six classes) fails.
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

import bots/spell_sweep/answer
import bots/sweep_gate.{type BadLine, type Verdict, BadLine, Verdict}
import gleam/int
import gleam/list
import gleam/order
import gleam/string

/// One line of the baseline: the class, the row's Spell4 id, the result word and whether the
/// real client checks the spell by sight.
pub type Line {
  Line(class_id: Int, spell4_id: Int, result: String, sample: Bool)
}

/// A run: the classes it seated and the line of each ability it listed.
pub type Run {
  Run(seated: List(Int), lines: List(Line))
}

/// The classes the sweep seats, the client's Class ids.
pub const classes = [1, 2, 3, 4, 5, 7]

/// The text of a file that holds a line of the table on each of its lines: the class, the row's Spell4 id, the
/// result word and `sample` when the real client checks the spell, else `-`,
/// separated by tabs.
pub fn render(lines lines: List(Line)) -> String {
  list.map(lines, fn(line) {
    string.join(
      [
        int.to_string(line.class_id),
        int.to_string(line.spell4_id),
        line.result,
        case line.sample {
          True -> "sample"
          False -> "-"
        },
      ],
      "\t",
    )
    <> "\n"
  })
  |> string.concat
}

/// The lines of a baseline file, or the first line that does not parse.
pub fn parse(text text: String) -> Result(List(Line), BadLine) {
  string.split(text, "\n")
  |> list.filter(fn(line) { line != "" })
  |> list.try_map(fn(line) {
    case string.split(line, "\t") {
      [class_id, spell4_id, result, sample] ->
        case int.parse(class_id), int.parse(spell4_id), sample, result {
          Ok(class_id), Ok(spell4_id), "sample", result if result != "" ->
            Ok(Line(class_id:, spell4_id:, result:, sample: True))
          Ok(class_id), Ok(spell4_id), "-", result if result != "" ->
            Ok(Line(class_id:, spell4_id:, result:, sample: False))
          _, _, _, _ -> Error(BadLine(line:))
        }
      _ -> Error(BadLine(line:))
    }
  })
}

/// The word of a row the plans leave out whose press the server refuses as an unknown spell
/// (4), or at a tier above 1 does not cast: the baseline holds the row and the plans' choice
/// not to build it. A row that becomes planned is a rise (a note); one that becomes unplanned is
/// a fall (a failure).
pub const unplanned_word = "unplanned"

/// How far a result word goes: a spell the plans leave out is -1, a refusal, no answer or a
/// spell not pressed is 0, a press that found no target 1, a cast or an effect 2.
pub fn rank(result result: String) -> Int {
  case result {
    word if word == unplanned_word -> -1
    "cast" | "effect" -> 2
    "no target" -> 1
    _ -> 0
  }
}

/// A run held to the baseline. A spell whose result is not the baseline's and not a strict rise
/// in rank fails, naming its class, its Spell4 id and both results: a lower rank is worse, and
/// another word of the same rank (a refusal that became another refusal or silence) is a change
/// a player would meet. A strict rise is a note that says to re-baseline. A spell the baseline
/// or the run lacks fails, and so does a run that seated fewer than the six classes. A spell
/// not pressed is compared by equality.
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
  sweep_gate.compare(
    baseline:,
    run: run.lines,
    whole: not_seated,
    key: fn(line: Line) { #(line.class_id, line.spell4_id) },
    compared: fn(_) { True },
    judge: fn(was, now) { judge(was:, now:) },
    run_lacks: fn(was) { lacks(was, "the run lacks it") },
    baseline_lacks: fn(now) { lacks(now, "the baseline lacks it") },
  )
}

fn lacks(line line: Line, why why: String) -> String {
  "class "
  <> int.to_string(line.class_id)
  <> " spell "
  <> int.to_string(line.spell4_id)
  <> ": "
  <> why
}

fn judge(was was: Line, now now: Line) -> Verdict {
  let named = fn(what) {
    lacks(
      now,
      what <> " (baseline: " <> was.result <> ", run: " <> now.result <> ")",
    )
  }
  case was.result == now.result {
    True -> Verdict([], [])
    False ->
      case
        was.result == answer.not_pressable_word
        || now.result == answer.not_pressable_word
      {
        True -> Verdict([named("a spell's pressability changed")], [])
        False ->
          case int.compare(rank(now.result), rank(was.result)) {
            order.Lt -> Verdict([named("it does worse")], [])
            order.Eq -> Verdict([named("it answers differently")], [])
            order.Gt ->
              Verdict([], [
                named("it does better, re-baseline to " <> now.result),
              ])
          }
      }
  }
}
