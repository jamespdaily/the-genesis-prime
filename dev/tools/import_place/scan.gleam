//// The answers of the scripts that read the client's area files.

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// Why an answer of the floor scan is refused.
pub type Refusal {
  WrongLines(lines: Int, places: Int)
  OtherPlace(said: String)
  EmptyLine
  NotAHeight(said: String)
}

/// The floor heights of each place asked, from `dungeon_scan.py floors`, which
/// answers one line to a place. `Error` for an answer short of a place.
pub fn floors(
  output output: String,
  asked asked: List(#(Float, Float)),
) -> Result(Dict(#(Float, Float), List(Float)), Refusal) {
  let lines = string.split(output, "\n") |> list.filter(fn(line) { line != "" })
  case list.strict_zip(asked, lines) {
    Error(_) -> Error(WrongLines(list.length(lines), list.length(asked)))
    Ok(pairs) ->
      list.try_map(pairs, fn(pair) {
        let #(place, line) = pair
        case string.split(line, " ") {
          [asked, ..found] ->
            case asked == argument(place) {
              True ->
                list.filter(found, fn(one) { one != "" })
                |> list.try_map(height)
                |> result.map(fn(heights) { #(place, heights) })
              False -> Error(OtherPlace(asked))
            }
          [] -> Error(EmptyLine)
        }
      })
      |> result.map(dict.from_list)
  }
}

fn height(one: String) -> Result(Float, Refusal) {
  case string.split_once(one, ":") {
    Ok(#(number, _)) ->
      float.parse(number) |> result.replace_error(NotAHeight(one))
    Error(Nil) -> Error(NotAHeight(one))
  }
}

pub fn describe(refusal refusal: Refusal) -> String {
  "the floor scan "
  <> case refusal {
    WrongLines(lines:, places:) ->
      "answered "
      <> int.to_string(lines)
      <> " lines for "
      <> int.to_string(places)
      <> " places"
    OtherPlace(said:) -> "answered for " <> said
    EmptyLine -> "answered an empty line"
    NotAHeight(said:) -> "gave no height in " <> said
  }
}

/// The place as the scan is asked for it.
pub fn argument(place place: #(Float, Float)) -> String {
  float.to_string(place.0) <> "," <> float.to_string(place.1)
}
