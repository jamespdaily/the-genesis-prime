//// The answers of the scripts that read the client's area files.

import gleam/dict.{type Dict}

/// The floor heights of each place asked, from `dungeon_scan.py floors`, which
/// answers one line to a place. `Error` for an answer short of a place.
pub fn floors(
  output _output: String,
  asked _asked: List(#(Float, Float)),
) -> Result(Dict(#(Float, Float), List(Float)), String) {
  todo
}

/// The place as the scan is asked for it.
pub fn argument(place _place: #(Float, Float)) -> String {
  todo
}
