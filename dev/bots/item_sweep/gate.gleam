//// How a run of the item sweep is held to the committed baseline: an item whose answer falls in
//// rank, changes to another word of its rank or changes what became of the item fails, so does
//// a changed Spell4 id or sample flag; an answer that rises with what became of the item
//// unchanged is a note to re-baseline (a rise that changes it fails); a run that
//// is not whole (a missing line, a new one, no seat) fails. The words and their ranks are the
//// spell sweep's (`spell_sweep/gate.rank`): a cast or an effect 2, no target 1, and a started
//// cast, a confirmed press, a refusal, no answer, a use not sent or an item not granted 0.
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

import bots/spell_sweep/gate as spell_gate
import bots/sweep_gate.{type BadLine, type Verdict, BadLine, Verdict}
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/string

/// One line of the baseline: one Item2 row, the spell its use starts, the answer's word, what
/// became of the item, and whether the real client checks the item by sight.
pub type Line {
  Line(
    item2_id: Int,
    spell4_id: Int,
    word: String,
    detail: String,
    gave: String,
    sample: Bool,
  )
}

/// A run: whether the bot was seated in the world, and the line of each item it listed.
pub type Run {
  Run(seated: Bool, lines: List(Line))
}

/// The text of a file that holds one line of the table on each of its lines, its six columns
/// separated by tabs: the Item2 id, the Spell4 id, the answer's word, what became of the item
/// (`removed`, `lowered`, `kept` or `-`), `sample` or `-`, and what the use gave (`answer.gave_text`).
pub fn render(lines lines: List(Line)) -> String {
  list.map(lines, fn(line) { render_line(line:) <> "\n" })
  |> string.concat
}

fn render_line(line line: Line) -> String {
  string.join(
    [
      int.to_string(line.item2_id),
      int.to_string(line.spell4_id),
      line.word,
      line.detail,
      case line.sample {
        True -> "sample"
        False -> "-"
      },
      line.gave,
    ],
    "\t",
  )
}

/// The lines of a baseline file, or the first line that does not parse.
pub fn parse(text text: String) -> Result(List(Line), BadLine) {
  string.split(text, "\n")
  |> list.filter(fn(line) { line != "" })
  |> list.try_map(fn(line) {
    let bad = BadLine(line:)
    // A baseline written before the sixth column holds five: its use gave `-`.
    let columns = case string.split(line, "\t") {
      [_, _, _, _, _] as five -> list.append(five, ["-"])
      other -> other
    }
    case columns {
      [item2_id, spell4_id, word, detail, sample, gave]
        if word != "" && detail != "" && gave != ""
      -> {
        use item2_id <- result.try(
          int.parse(item2_id) |> result.replace_error(bad),
        )
        use spell4_id <- result.try(
          int.parse(spell4_id) |> result.replace_error(bad),
        )
        use sample <- result.try(case sample {
          "sample" -> Ok(True)
          "-" -> Ok(False)
          _ -> Error(bad)
        })
        Ok(Line(item2_id:, spell4_id:, word:, detail:, gave:, sample:))
      }
      _ -> Error(bad)
    }
  })
}

/// A run held to the baseline.
pub fn compare(baseline baseline: List(Line), run run: Run) -> Verdict {
  sweep_gate.compare(
    baseline:,
    run: run.lines,
    whole: case run.seated {
      True -> []
      False -> ["the bot was not seated in the world: no item was used"]
    },
    key: fn(line: Line) { line.item2_id },
    compared: fn(_) { True },
    judge: fn(was, now) { judge(was:, now:) },
    run_lacks: fn(was) { name(was) <> ": the run lacks it" },
    baseline_lacks: fn(now) { name(now) <> ": the baseline lacks it" },
  )
}

fn name(line line: Line) -> String {
  "item " <> int.to_string(line.item2_id)
}

/// What one line says against its baseline line: every way it differs that is not a rise in
/// rank fails (one failure, all its reasons), a changed fate of the item among them whatever the
/// word does, and a gave the baseline held that is lost or changed; a rise of the word with the fate
/// unchanged, or a gave where the baseline had none, is a note.
fn judge(was was: Line, now now: Line) -> Verdict {
  let by_rank =
    int.compare(spell_gate.rank(now.word), spell_gate.rank(was.word))
  let reasons =
    list.flatten([
      case was.spell4_id != now.spell4_id {
        True -> [
          "spell "
          <> int.to_string(was.spell4_id)
          <> " -> "
          <> int.to_string(now.spell4_id)
          <> " (re-baseline by hand)",
        ]
        False -> []
      },
      case was.sample != now.sample {
        True -> ["sample flag changed (re-baseline by hand)"]
        False -> []
      },
      case was.detail != now.detail {
        True -> [
          "item "
          <> was.detail
          <> " -> "
          <> now.detail
          <> " (re-baseline by hand)",
        ]
        False -> []
      },
      case was.word == now.word, by_rank {
        True, _ -> []
        False, order.Lt -> [
          was.word <> " -> " <> now.word <> " (fell in rank)",
        ]
        False, order.Eq -> [
          was.word <> " -> " <> now.word <> " (another answer of the same rank)",
        ]
        False, order.Gt -> []
      },
      case was.gave != "-" && was.gave != now.gave {
        True -> [
          "gave " <> was.gave <> " -> " <> now.gave <> " (lost or changed)",
        ]
        False -> []
      },
    ])
  let gave_appeared = was.gave == "-" && now.gave != "-"
  case reasons, by_rank == order.Gt && was.word != now.word {
    [], False if gave_appeared ->
      Verdict(failures: [], notes: [
        name(now)
        <> ": gave "
        <> now.gave
        <> "; re-baseline to "
        <> string.replace(render_line(line: now), "\t", " | "),
      ])
    [], True ->
      Verdict(failures: [], notes: [
        name(now)
        <> ": "
        <> was.word
        <> " -> "
        <> now.word
        <> "; re-baseline to "
        <> string.replace(render_line(line: now), "\t", " | "),
      ])
    [], False -> Verdict(failures: [], notes: [])
    reasons, _ ->
      Verdict(
        failures: [name(now) <> ": " <> string.join(reasons, "; ")],
        notes: [],
      )
  }
}
