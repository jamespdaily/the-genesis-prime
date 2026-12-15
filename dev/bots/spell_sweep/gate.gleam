//// How a run of the sweep is held to the committed baseline: a spell whose result is not the
//// baseline's and not a rise in rank fails, one that rises is a line to re-baseline, and a run
//// that is not whole (a missing spell, a new one, fewer than six classes) fails.
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

import bots/spell_sweep/answer
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/string

/// One line of the baseline: the class, the tier-1 spell, the result word and whether the
/// real client checks the spell by sight.
pub type Line {
  Line(class_id: Int, spell4_id: Int, result: String, sample: Bool)
}

/// A run: the classes it seated and the line of each ability it listed.
pub type Run {
  Run(seated: List(Int), lines: List(Line))
}

/// What the comparison says: failures end the gate, notes are printed.
pub type Verdict {
  Verdict(failures: List(String), notes: List(String))
}

/// The classes the sweep seats, the client's Class ids.
pub const classes = [1, 2, 3, 4, 5, 7]

/// A line of a baseline file that is not a line of the table.
pub type BadLine {
  BadLine(line: String)
}

/// The text of a file that holds a line of the table on each of its lines: the class, the tier-1
/// Spell4 id, the result word and `sample` when the real client checks the spell, else `-`,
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

/// How far a result word goes: a refusal, no answer or a spell not pressed is 0, a press that
/// found no target 1, a cast or an effect 2.
pub fn rank(result result: String) -> Int {
  case result {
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
  let in_run = key_by_spell(run.lines)
  let in_baseline = key_by_spell(baseline)
  let from_baseline =
    list.map(baseline, fn(was) {
      case dict.get(in_run, #(was.class_id, was.spell4_id)) {
        Error(Nil) -> Verdict([lacks(was, "the run lacks it")], [])
        Ok(now) -> judge(was:, now:)
      }
    })
  let new_in_run =
    list.filter_map(run.lines, fn(now) {
      case dict.has_key(in_baseline, #(now.class_id, now.spell4_id)) {
        True -> Error(Nil)
        False -> Ok(lacks(now, "the baseline lacks it"))
      }
    })
  Verdict(
    failures: list.flatten([
      not_seated,
      list.flat_map(from_baseline, fn(verdict) { verdict.failures }),
      new_in_run,
    ]),
    notes: list.flat_map(from_baseline, fn(verdict) { verdict.notes }),
  )
}

fn key_by_spell(lines lines: List(Line)) -> dict.Dict(#(Int, Int), Line) {
  list.map(lines, fn(line) { #(#(line.class_id, line.spell4_id), line) })
  |> dict.from_list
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
