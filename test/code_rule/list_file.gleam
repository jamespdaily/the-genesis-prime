//// The shape the code rules' checked-in lists share: one row per line, blank
//// lines ignored, and the rows sorted with none repeated.

import code_rule/source.{type Breach, Breach}
import gleam/int
import gleam/list
import gleam/order
import gleam/string

/// The non-blank rows of a list file, each trimmed and with its line of the
/// file (from 1).
pub fn rows(text text: String) -> List(#(String, Int)) {
  text
  |> string.split("\n")
  |> list.index_map(fn(row, index) { #(string.trim(row), index + 1) })
  |> list.filter(fn(entry) { entry.0 != "" })
}

/// The message of a row that does not have the words its list gives.
pub fn bad_row(line line: Int, what what: String) -> String {
  "line " <> int.to_string(line) <> " of the list " <> what
}

/// The rows of a list of two words each, with their line of the file. A row
/// that is not two words split by one space panics with `bad_row` and `what`.
pub fn pairs(
  text text: String,
  what what: String,
) -> List(#(String, String, Int)) {
  rows(text:)
  |> list.map(fn(entry) {
    let #(row, line) = entry
    let assert [first, second] = string.split(row, " ") as bad_row(line:, what:)
    #(first, second, line)
  })
}

/// A breach at a row's line of its list file: the row's `name`, then `what`.
pub fn breach(
  path path: String,
  line line: Int,
  name name: String,
  what what: String,
) -> Breach {
  Breach(path:, line:, rule: name <> " " <> what)
}

/// The breaches of a list read against what the code holds: `unlisted` makes one for each
/// found item no row `matches`, and `gone` one for each row no found item matches. The
/// caller words each and gives each its place.
pub fn against_found(
  found found: List(item),
  rows rows: List(row),
  matches matches: fn(row, item) -> Bool,
  unlisted unlisted: fn(item) -> Breach,
  gone gone: fn(row) -> Breach,
) -> List(Breach) {
  let unlisted_breaches =
    list.filter(found, fn(item) { !list.any(rows, matches(_, item)) })
    |> list.map(unlisted)
  let gone_breaches =
    list.filter(rows, fn(row) { !list.any(found, matches(row, _)) })
    |> list.map(gone)
  list.append(unlisted_breaches, gone_breaches)
}

/// A breach, at the row's line of the list file, for each row that is not
/// after the row before it by `compare`: out of order or repeated. `name`
/// writes the row for the breach's text, and `what` ends it.
pub fn disordered(
  rows rows: List(row),
  compare compare: fn(row, row) -> order.Order,
  path path: String,
  line line: fn(row) -> Int,
  name name: fn(row) -> String,
  what what: String,
) -> List(Breach) {
  list.zip(rows, list.drop(rows, 1))
  |> list.filter_map(fn(pair) {
    let #(before, row) = pair
    case compare(before, row) {
      order.Lt -> Error(Nil)
      order.Eq | order.Gt ->
        Ok(breach(path:, line: line(row), name: name(row), what:))
    }
  })
}

/// A breach at the last row, at its line of the list file, when the list holds more than
/// `most_rows` rows: the `what` follows the row's name.
pub fn past_the_most(
  rows rows: List(row),
  most_rows most_rows: Int,
  path path: String,
  line line: fn(row) -> Int,
  name name: fn(row) -> String,
  what what: String,
) -> List(Breach) {
  case list.length(rows) > most_rows, list.last(rows) {
    True, Ok(last) -> [
      breach(path:, line: line(last), name: name(last), what: what),
    ]
    True, Error(Nil) | False, _ -> []
  }
}

/// A breach at the last row, at its line of the list file, when the list holds fewer than
/// `most_rows` rows: a list that may only shrink must lower its count in the same change, so
/// a gone row is no slack for a new one. The `what` follows the row's name.
pub fn under_the_most(
  rows rows: List(row),
  most_rows most_rows: Int,
  path path: String,
  line line: fn(row) -> Int,
  name name: fn(row) -> String,
  what what: String,
) -> List(Breach) {
  case list.length(rows) < most_rows, list.last(rows) {
    True, Ok(last) -> [
      breach(path:, line: line(last), name: name(last), what: what),
    ]
    True, Error(Nil) | False, _ -> []
  }
}
