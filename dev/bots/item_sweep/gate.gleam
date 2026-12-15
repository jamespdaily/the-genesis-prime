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

import bots/spell_sweep/gate.{type BadLine, type Verdict, BadLine, Verdict} as spell_gate
import gleam/dict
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
    sample: Bool,
  )
}

/// A run: whether the bot was seated in the world, and the line of each item it listed.
pub type Run {
  Run(seated: Bool, lines: List(Line))
}

/// The text of a file that holds one line of the table on each of its lines, its five columns
/// separated by tabs: the Item2 id, the Spell4 id, the answer's word, what became of the item
/// (`removed`, `lowered`, `kept` or `-`), and `sample` or `-`.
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
    case string.split(line, "\t") {
      [item2_id, spell4_id, word, detail, sample]
        if word != "" && detail != ""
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
        Ok(Line(item2_id:, spell4_id:, word:, detail:, sample:))
      }
      _ -> Error(bad)
    }
  })
}

/// A run held to the baseline.
pub fn compare(baseline baseline: List(Line), run run: Run) -> Verdict {
  let in_run = keyed(run.lines)
  let in_baseline = keyed(baseline)
  let from_baseline =
    list.map(baseline, fn(was) {
      case dict.get(in_run, was.item2_id) {
        Ok(now) -> judge(was:, now:)
        Error(Nil) ->
          Verdict(failures: [name(was) <> ": the run lacks it"], notes: [])
      }
    })
  let new_in_run =
    list.filter_map(run.lines, fn(now) {
      case dict.has_key(in_baseline, now.item2_id) {
        True -> Error(Nil)
        False -> Ok(name(now) <> ": the baseline lacks it")
      }
    })
  Verdict(
    failures: list.flatten([
      case run.seated {
        True -> []
        False -> ["the bot was not seated in the world: no item was used"]
      },
      list.flat_map(from_baseline, fn(verdict) { verdict.failures }),
      new_in_run,
    ]),
    notes: list.flat_map(from_baseline, fn(verdict) { verdict.notes }),
  )
}

fn keyed(lines lines: List(Line)) -> dict.Dict(Int, Line) {
  list.map(lines, fn(line) { #(line.item2_id, line) }) |> dict.from_list
}

fn name(line line: Line) -> String {
  "item " <> int.to_string(line.item2_id)
}

/// What one line says against its baseline line: every way it differs that is not a rise in
/// rank fails (one failure, all its reasons), a changed fate of the item among them whatever the
/// word does; a rise of the word with the fate unchanged is a note.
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
    ])
  case reasons, by_rank == order.Gt && was.word != now.word {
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
