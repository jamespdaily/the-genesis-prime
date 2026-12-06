//// Reading the markup the dashboard's views draw, for the tests that look at it:
//// the opening tags of one element name, and the attributes of one tag.

import gleam/list
import gleam/pair
import gleam/result
import gleam/string

/// The text of every opening tag called `name` in `html`, from `<` to `>`.
pub fn opening_tags(html: String, name: String) -> List(String) {
  case string.split(html, "<" <> name) {
    [] -> []
    [_, ..pieces] ->
      list.filter_map(pieces, fn(piece) {
        case string.first(piece), string.split_once(piece, ">") {
          Ok(" "), Ok(#(inside, _)) | Ok(">"), Ok(#(inside, _)) ->
            Ok("<" <> name <> inside <> ">")
          _, _ -> Error(Nil)
        }
      })
  }
}

/// The value of an attribute of an opening tag.
pub fn attribute_value(tag: String, name: String) -> Result(String, Nil) {
  string.split_once(tag, " " <> name <> "=\"")
  |> result.try(fn(split) { string.split_once(split.1, "\"") })
  |> result.map(pair.first)
}
