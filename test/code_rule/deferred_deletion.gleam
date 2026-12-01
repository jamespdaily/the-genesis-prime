//// The deferred-deletion rule: no file says a part of the server is deleted later.
//// A note of that kind goes stale when the part is not built, and a test's reason
//// names what the test checks, not when it goes.
////
//// ```
//// a text file ─▶ each line that holds a phrase of `phrases`, in any case ─▶ a breach
//// ```

import code_rule/source.{type Breach, type SourceFile, Breach}
import gleam/list
import gleam/string

/// The phrases of such a note.
pub const phrases: List(String) = [
  "until 11b", "part 11b deletes", "the host is deleted",
]

/// The breaches of one file: each line that holds a phrase of `phrases`, whatever the case.
pub fn breaches(file file: SourceFile) -> List(Breach) {
  string.split(file.text, "\n")
  |> list.index_map(fn(line, index) { #(string.lowercase(line), index + 1) })
  |> list.filter_map(fn(entry) {
    let #(line, number) = entry
    case list.find(phrases, string.contains(line, _)) {
      Ok(phrase) ->
        Ok(Breach(
          path: file.path,
          line: number,
          rule: "a note that a part is deleted later: " <> phrase,
        ))
      Error(Nil) -> Error(Nil)
    }
  })
}
