//// The repository's Gleam source, read for the code-rule tests.

import gleam/list
import gleam/string
import simplifile

/// One source file: its path from the repository root, and its text.
pub type SourceFile {
  SourceFile(path: String, text: String)
}

/// A place where a file breaks a code rule.
pub type Breach {
  Breach(path: String, line: Int, rule: String)
}

/// The text of a file, which a test cannot go on without.
pub fn read(path: String) -> String {
  let assert Ok(text) = simplifile.read(path) as { "could not read " <> path }
  text
}

/// Every `.gleam` file under a directory, sorted by path.
pub fn files(under directory: String) -> List(SourceFile) {
  let assert Ok(paths) = simplifile.get_files(directory)
    as { "the directory could not be listed: " <> directory }
  paths
  |> list.filter(string.ends_with(_, ".gleam"))
  |> list.sort(string.compare)
  |> list.map(fn(path) { SourceFile(path:, text: read(path)) })
}

/// The text between each pair of quotes of a line; a backslash keeps the quote after it inside
/// the text.
pub fn quoted(text: String) -> List(String) {
  let state =
    list.fold(
      string.to_graphemes(text),
      #(False, False, "", []),
      fn(state, grapheme) {
        let #(inside, escaped, current, found) = state
        case inside, escaped, grapheme {
          False, _, "\"" -> #(True, False, "", found)
          False, _, _ -> state
          True, True, _ -> #(True, False, current <> grapheme, found)
          True, False, "\\" -> #(True, True, current <> grapheme, found)
          True, False, "\"" -> #(False, False, "", [current, ..found])
          True, False, _ -> #(True, False, current <> grapheme, found)
        }
      },
    )
  list.reverse(state.3)
}
