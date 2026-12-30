//// The gaps of the places for the coverage measure (`tools/coverage/gaps`).
////
//// A place file (`priv/places`) states what the server leaves undone in its place as a line
//// of its own, `-- Gap: <sentence>`, so a change that closes one edits the one file. A gap
//// that holds for every place is stated here.

import genesis_prime/data/gap.{type Entry, Entry}
import gleam/list
import gleam/string
import simplifile

const folder = "priv/places"

/// The sentences of the text's `-- Gap: ` lines, in order.
pub fn sentences(text: String) -> List(String) {
  use line <- list.filter_map(string.split(text, "\n"))
  case line {
    "-- Gap: " <> sentence -> Ok(sentence)
    _ -> Error(Nil)
  }
}

/// The gaps of every place file, in the files' name order, and then of them all.
pub fn gaps() -> List(Entry) {
  let assert Ok(names) = simplifile.read_directory(folder)
    as "the folder of place files"
  let written =
    names
    |> list.filter(string.ends_with(_, ".sql"))
    |> list.sort(string.compare)
    |> list.flat_map(fn(name) {
      let assert Ok(text) = simplifile.read(folder <> "/" <> name)
        as "a place file"
      sentences(text)
    })
  list.map(
    list.append(written, [
      "after a place's file goes in again, a saved quest forgets which of the place's stands it has used, so one object can count twice, and a stand added before another can change which stand a mark of a saved checklist means; which quest objectives count a stand of a place is not listed",
    ]),
    Entry(area: "Dungeons", missing: _),
  )
}
