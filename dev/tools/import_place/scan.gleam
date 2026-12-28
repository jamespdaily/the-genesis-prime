//// The answer of the script that reads the client's floors.

import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/result
import gleam/string

/// The floor heights of each place asked, from `dungeon_scan.py floors`, which
/// answers one line to a place. `Error(Nil)` for an answer that is not one line to
/// each place in order.
pub fn floors(
  output output: String,
  asked asked: List(#(Float, Float)),
) -> Result(Dict(#(Float, Float), List(Float)), Nil) {
  let lines = string.split(output, "\n") |> list.filter(fn(line) { line != "" })
  use pairs <- result.try(
    list.strict_zip(asked, lines) |> result.replace_error(Nil),
  )
  list.try_map(pairs, fn(pair) {
    let #(place, line) = pair
    use #(said, found) <- result.try(string.split_once(line, " "))
    case said == argument(place) {
      True ->
        string.split(found, " ")
        |> list.filter(fn(one) { one != "" })
        |> list.try_map(height)
        |> result.map(fn(heights) { #(place, heights) })
      False -> Error(Nil)
    }
  })
  |> result.map(dict.from_list)
}

fn height(one: String) -> Result(Float, Nil) {
  use #(number, _) <- result.try(string.split_once(one, ":"))
  float.parse(number)
}

/// The place as the scan is asked for it.
pub fn argument(place place: #(Float, Float)) -> String {
  float.to_string(place.0) <> "," <> float.to_string(place.1)
}
