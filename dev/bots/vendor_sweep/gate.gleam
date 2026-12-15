//// How a run of the sweep is held to the committed baseline: a line whose words (buy, refund sale
//// and plain sale each) fall in rank or change to another word of the same rank fails, so does
//// one whose credits differ; a word that rises is a note to re-baseline; a run that is not whole
//// (a missing line, a new one, a vendor not seated) fails.
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/string

/// One line of the baseline: one `vendor_item` row, the words of its buy, its refund sale (inside
/// the window) and its plain sale (after it), the credits each moved, and whether the real
/// client checks the item by sight.
pub type Line {
  Line(
    creature_id: Int,
    position: Int,
    item2_id: Int,
    buy: String,
    refund: String,
    sell: String,
    spent: Int,
    refunded: Int,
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

/// The text of a file that holds one line of the table on each of its lines, its ten columns
/// separated by tabs: the creature, the position, the Item2 id, the buy word, the refund word,
/// the credits spent, the credits refunded, the plain sale word, the credits gained, and
/// `sample` or `-`.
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
      line.refund,
      int.to_string(line.spent),
      int.to_string(line.refunded),
      line.sell,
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
    [
      creature,
      position,
      item,
      buy,
      refund,
      spent,
      refunded,
      sell,
      gained,
      sample,
    ] -> {
      use creature_id <- result.try(number(creature, bad))
      use position <- result.try(number(position, bad))
      use item2_id <- result.try(number(item, bad))
      use spent <- result.try(number(spent, bad))
      use refunded <- result.try(number(refunded, bad))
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
        refund:,
        sell:,
        spent:,
        refunded:,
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
  let in_run = keyed(run.lines)
  let in_baseline = keyed(baseline)
  let verdicts =
    list.filter(baseline, fn(line) {
      !list.contains(unseated, line.creature_id)
    })
    |> list.map(fn(was) {
      case dict.get(in_run, row_key(was)) {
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
      case dict.has_key(in_baseline, row_key(now)) {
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

fn row_key(line line: Line) -> #(Int, Int, Int) {
  #(line.creature_id, line.position, line.item2_id)
}

fn keyed(lines lines: List(Line)) -> dict.Dict(#(Int, Int, Int), Line) {
  list.map(lines, fn(line) { #(row_key(line), line) }) |> dict.from_list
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
  let refund = word_change(what: "refund", was: was.refund, now: now.refund)
  let sell = word_change(what: "sale", was: was.sell, now: now.sell)
  let spent =
    credits_change(
      what: "spent",
      same_word: was.buy == now.buy,
      was: was.spent,
      now: now.spent,
    )
  let refunded =
    credits_change(
      what: "refunded",
      same_word: was.refund == now.refund,
      was: was.refunded,
      now: now.refunded,
    )
  let gained =
    credits_change(
      what: "gained",
      same_word: was.sell == now.sell,
      was: was.gained,
      now: now.gained,
    )
  let sample = case was.sample != now.sample {
    True -> ["sample flag changed (re-baseline by hand)"]
    False -> []
  }
  let failures =
    list.flatten([
      list.filter_map([buy, refund, sell], fn(change) {
        case change {
          Fell(text) -> Ok(text)
          _ -> Error(Nil)
        }
      }),
      spent,
      refunded,
      gained,
      sample,
    ])
  let rises =
    list.filter_map([buy, refund, sell], fn(change) {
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

/// The failure for credits that differ although the word of the answer is the same; none when
/// the word changed (the word's own change is the failure then) or the credits are the same.
fn credits_change(
  what what: String,
  same_word same_word: Bool,
  was was: Int,
  now now: Int,
) -> List(String) {
  case same_word && was != now {
    True -> [
      "credits "
      <> what
      <> " "
      <> int.to_string(was)
      <> " -> "
      <> int.to_string(now)
      <> " (re-baseline by hand)",
    ]
    False -> []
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
