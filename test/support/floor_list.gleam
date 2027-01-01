//// The lists of floors under `test/fixture`: a header, then one line a place, its x, its z
//// and the floor heights the client's files give there, lowest first
//// (`scripts/data/dungeon_scan.py floors`).

import gleam/list
import gleam/string
import simplifile
import support/route_world_data

/// The places of the list at `path`: x, z and the floors.
pub fn read(path path: String) -> List(#(Float, Float, List(Float))) {
  let assert Ok(text) = simplifile.read(path) as "the list is committed"
  let assert [_header, ..lines] = string.split(string.trim_end(text), "\n")
  list.map(lines, fn(line) {
    let assert [x, z, heights] = string.split(line, "\t") as line
    #(
      route_world_data.number(x),
      route_world_data.number(z),
      list.map(string.split(heights, " "), route_world_data.number),
    )
  })
}
