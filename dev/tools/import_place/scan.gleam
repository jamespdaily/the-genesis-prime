//// The answers of the scripts that read the client's area files.

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// The floor heights of each place asked, from `dungeon_scan.py floors`, which
/// answers one line to a place. `Error` for an answer short of a place.
pub fn floors(
  output output: String,
  asked asked: List(#(Float, Float)),
) -> Result(Dict(#(Float, Float), List(Float)), String) {
  let lines = string.split(output, "\n") |> list.filter(fn(line) { line != "" })
  case list.strict_zip(asked, lines) {
    Error(_) ->
      Error(
        "the floor scan answered "
        <> int.to_string(list.length(lines))
        <> " lines for "
        <> int.to_string(list.length(asked))
        <> " places",
      )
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
              False -> Error("the floor scan answered for " <> asked)
            }
          [] -> Error("the floor scan answered an empty line")
        }
      })
      |> result.map(dict.from_list)
  }
}

fn height(one: String) -> Result(Float, String) {
  case string.split_once(one, ":") {
    Ok(#(number, _)) ->
      float.parse(number)
      |> result.replace_error("the floor scan gave the height " <> number)
    Error(Nil) -> Error("the floor scan gave " <> one)
  }
}

/// The place as the scan is asked for it.
pub fn argument(place place: #(Float, Float)) -> String {
  float.to_string(place.0) <> "," <> float.to_string(place.1)
}
