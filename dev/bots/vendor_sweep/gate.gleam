//// How a run of the sweep is held to the committed baseline: a line whose words fall in rank or
//// change to another word of the same rank fails, so does one whose credits differ; a word that
//// rises is a note to re-baseline; a run that is not whole (a missing line, a new one, a vendor
//// not seated) fails.
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

import gleam/bool
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/string

/// One line of the baseline: one `vendor_item` row, the words of its buy and its sale, the
/// credits each moved, and whether the real client checks the item by sight.
pub type Line {
  Line(
    creature_id: Int,
    position: Int,
    item2_id: Int,
    buy: String,
    sell: String,
    spent: Int,
    gained: Int,
    sample: Bool,
  )
}

/// A run: the vendors it seated and the line of each stock row it listed.
pub type Run {
  Run(seated: List(Int), lines: List(Line))
}

/// What the comparison says: failures end the gate, notes are printed.
pub type Verdict {
  Verdict(failures: List(String), notes: List(String))
}

/// A line of a baseline file that is not a line of the table.
pub type BadLine {
  BadLine(line: String)
}

/// The text of a file that holds one line of the table on each of its lines, its eight columns
/// separated by tabs: the creature, the position, the Item2 id, the buy word, the sale word,
/// the credits spent, the credits gained, and `sample` or `-`.
pub fn render(lines lines: List(Line)) -> String {
  list.map(lines, fn(line) { render_line(line:) <> "\n" })
  |> string.concat
}

fn render_line(line line: Line) -> String {
  string.join(
    [
      int.to_string(line.creature_id),
      int.to_string(line.position),
      int.to_string(line.item2_id),
      line.buy,
      line.sell,
      int.to_string(line.spent),
      int.to_string(line.gained),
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
  let lines = case string.ends_with(text, "\n") {
    True -> string.drop_end(text, 1)
    False -> text
  }
  case lines {
    "" -> Ok([])
    lines -> list.try_map(string.split(lines, "\n"), parse_line)
  }
}

fn parse_line(line line: String) -> Result(Line, BadLine) {
  let bad = BadLine(line:)
  case string.split(line, "\t") {
    [creature, position, item, buy, sell, spent, gained, sample] -> {
      use creature_id <- result.try(number(creature, bad))
      use position <- result.try(number(position, bad))
      use item2_id <- result.try(number(item, bad))
      use spent <- result.try(number(spent, bad))
      use gained <- result.try(number(gained, bad))
      use sample <- result.try(case sample {
        "sample" -> Ok(True)
        "-" -> Ok(False)
        _ -> Error(bad)
      })
      Ok(Line(
        creature_id:,
        position:,
        item2_id:,
        buy:,
        sell:,
        spent:,
        gained:,
        sample:,
      ))
    }
    _ -> Error(bad)
  }
}

fn number(text text: String, bad bad: BadLine) -> Result(Int, BadLine) {
  int.parse(text) |> result.replace_error(bad)
}

/// How good a word is: an answer that did what a player asked is 2, an item the window does not
/// list is 1, anything else (a refusal, no answer, a mismatch) is 0.
fn rank(word word: String) -> Int {
  case word {
    "bought" | "sold" -> 2
    "not offered" -> 1
    _ -> 0
  }
}

/// A run held to the baseline.
pub fn compare(baseline baseline: List(Line), run run: Run) -> Verdict {
  let vendors = list.unique(list.map(baseline, fn(line) { line.creature_id }))
  let unseated =
    list.filter(vendors, fn(creature_id) {
      !list.contains(run.seated, creature_id)
    })
  let unseated_failures =
    list.map(unseated, fn(creature_id) {
      "vendor "
      <> int.to_string(creature_id)
      <> " is in the baseline and was not seated in the run"
    })
  let held =
    list.filter(baseline, fn(line) {
      !list.contains(unseated, line.creature_id)
    })
  let verdicts =
    list.map(held, fn(was) {
      case list.find(run.lines, fn(now) { same_row(was, now) }) {
        Ok(now) -> line_verdict(was:, now:)
        Error(Nil) ->
          Verdict(
            failures: [name(was) <> " is missing from the run"],
            notes: [],
          )
      }
    })
  let new_failures =
    list.filter_map(run.lines, fn(now) {
      case list.any(baseline, fn(was) { same_row(was, now) }) {
        True -> Error(Nil)
        False -> Ok(name(now) <> " is not in the baseline")
      }
    })
  Verdict(
    failures: list.flatten([
      unseated_failures,
      list.flat_map(verdicts, fn(verdict) { verdict.failures }),
      new_failures,
    ]),
    notes: list.flat_map(verdicts, fn(verdict) { verdict.notes }),
  )
}

fn same_row(a a: Line, b b: Line) -> Bool {
  a.creature_id == b.creature_id
  && a.position == b.position
  && a.item2_id == b.item2_id
}

fn name(line line: Line) -> String {
  "vendor "
  <> int.to_string(line.creature_id)
  <> " position "
  <> int.to_string(line.position)
  <> " item "
  <> int.to_string(line.item2_id)
}

/// What one line says against its baseline line: a word that fell, a refusal that became
/// another word of its rank, or credits that differ fail the line (one failure, all its
/// reasons); a word that rose and nothing worse is a note to re-baseline.
fn line_verdict(was was: Line, now now: Line) -> Verdict {
  let buy = word_change(what: "buy", was: was.buy, now: now.buy)
  let sell = word_change(what: "sale", was: was.sell, now: now.sell)
  let spent = case was.buy == now.buy && was.spent != now.spent {
    True -> [
      "credits spent "
      <> int.to_string(was.spent)
      <> " -> "
      <> int.to_string(now.spent)
      <> " (re-baseline by hand)",
    ]
    False -> []
  }
  let gained = case was.sell == now.sell && was.gained != now.gained {
    True -> [
      "credits gained "
      <> int.to_string(was.gained)
      <> " -> "
      <> int.to_string(now.gained)
      <> " (re-baseline by hand)",
    ]
    False -> []
  }
  let sample = case was.sample != now.sample {
    True -> ["sample flag changed (re-baseline by hand)"]
    False -> []
  }
  let failures =
    list.flatten([
      list.filter_map([buy, sell], fn(change) {
        case change {
          Fell(text) -> Ok(text)
          _ -> Error(Nil)
        }
      }),
      spent,
      gained,
      sample,
    ])
  let rises =
    list.filter_map([buy, sell], fn(change) {
      case change {
        Rose(text) -> Ok(text)
        _ -> Error(Nil)
      }
    })
  use <- bool.guard(
    failures != [],
    Verdict(
      failures: [name(now) <> ": " <> string.join(failures, "; ")],
      notes: [],
    ),
  )
  case rises {
    [] -> Verdict(failures: [], notes: [])
    rises ->
      Verdict(failures: [], notes: [
        name(now)
        <> ": "
        <> string.join(rises, "; ")
        <> "; re-baseline to "
        <> string.replace(render_line(line: now), "\t", " | "),
      ])
  }
}

type Change {
  Same
  Fell(String)
  Rose(String)
}

fn word_change(what what: String, was was: String, now now: String) -> Change {
  let text = what <> " " <> was <> " -> " <> now
  case was == now, int.compare(rank(now), rank(was)) {
    True, _ -> Same
    False, order.Lt -> Fell(text <> " (fell in rank)")
    False, order.Gt -> Rose(text)
    False, order.Eq -> Fell(text <> " (another answer of the same rank)")
  }
}
