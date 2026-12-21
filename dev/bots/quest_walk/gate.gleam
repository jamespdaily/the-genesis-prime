//// How a run of the quest walker is held to the committed baseline: a quest whose word falls
//// in rank, changes to another word of its rank, or keeps its word with another detail fails;
//// a word that rises is a note to re-baseline; a run that is not whole (a missing line, a new
//// one) fails. The words and their ranks: `completed` 4, `achieved` 3, `accepted` 2,
//// `stopped` 1 (the walker's plan has no step for a slot or the server's step did not go on),
//// and `refused` 0 (the server declined an accept the client's checks pass); `unwalkable` (no
//// walk was made) also ranks 0.
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

import bots/sweep_gate.{type BadLine, type Verdict, BadLine, Verdict}
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/string

/// One line of the baseline: a Quest2 id, the word for how far the walk got, and a detail
/// (`-` where there is none).
pub type Line {
  Line(quest_id: Int, word: String, detail: String)
}

/// How far a word is: the higher the further. A word that is none of the five is 0.
pub fn rank(word word: String) -> Int {
  case word {
    "completed" -> 4
    "achieved" -> 3
    "accepted" -> 2
    "stopped" -> 1
    _ -> 0
  }
}

/// The text of a baseline file, one line of three tab-separated columns for each quest: the
/// Quest2 id, the word and the detail.
pub fn render(lines lines: List(Line)) -> String {
  list.map(lines, fn(line) { render_line(line:) <> "\n" })
  |> string.concat
}

fn render_line(line line: Line) -> String {
  string.join([int.to_string(line.quest_id), line.word, line.detail], "\t")
}

/// The lines of a baseline file, or the first line that does not parse.
pub fn parse(text text: String) -> Result(List(Line), BadLine) {
  string.split(text, "\n")
  |> list.filter(fn(line) { line != "" })
  |> list.try_map(fn(line) {
    case string.split(line, "\t") {
      [quest_id, word, detail] if word != "" && detail != "" ->
        int.parse(quest_id)
        |> result.map(Line(quest_id: _, word:, detail:))
        |> result.replace_error(BadLine(line:))
      _ -> Error(BadLine(line:))
    }
  })
}

/// A run held to the baseline.
pub fn compare(baseline baseline: List(Line), run run: List(Line)) -> Verdict {
  sweep_gate.compare(
    baseline:,
    run:,
    whole: [],
    key: fn(line: Line) { line.quest_id },
    compared: fn(_) { True },
    judge: fn(was, now) { judge(was:, now:) },
    run_lacks: fn(was) { name(was) <> ": the run lacks it" },
    baseline_lacks: fn(now) { name(now) <> ": the baseline lacks it" },
  )
}

fn name(line line: Line) -> String {
  "quest " <> int.to_string(line.quest_id)
}

/// What one line says against its baseline line.
fn judge(was was: Line, now now: Line) -> Verdict {
  let said = name(now) <> ": " <> was.word <> " -> " <> now.word
  case int.compare(rank(now.word), rank(was.word)), was.word == now.word {
    order.Lt, _ -> Verdict(failures: [said <> " (fell in rank)"], notes: [])
    order.Gt, _ ->
      Verdict(failures: [], notes: [
        said
        <> "; re-baseline to "
        <> string.replace(render_line(line: now), "\t", " | "),
      ])
    order.Eq, False ->
      Verdict(failures: [said <> " (another word of the same rank)"], notes: [])
    order.Eq, True ->
      case was.detail == now.detail {
        True -> Verdict(failures: [], notes: [])
        False ->
          Verdict(
            failures: [
              name(now)
              <> ": "
              <> was.word
              <> " with another detail, "
              <> was.detail
              <> " -> "
              <> now.detail
              <> " (re-baseline by hand)",
            ],
            notes: [],
          )
      }
  }
}
