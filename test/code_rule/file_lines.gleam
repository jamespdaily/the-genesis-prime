//// The file-lines rule: the character's rule file and each of its step modules hold no more
//// lines than their ceiling, so a file that many features edit cannot grow back.
////
//// ```
//// each file ──► character_rule.gleam ───────────► at most 3,000 lines
////               character/**/*_step.gleam ──────► at most 2,000 lines
////               any other ──────────────────────► no ceiling
//// ```
////
//// A ceiling is a round number, not the file's count, so that a change to a file under it
//// edits no list.

import code_rule/source.{type Breach, type SourceFile, Breach}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

const folder = "src/genesis_prime/character/"

const router = "src/genesis_prime/character/character_rule.gleam"

const router_ceiling = 3000

const step_ceiling = 2000

/// A breach for each file of the character that has more lines than its ceiling.
pub fn breaches(files files: List(SourceFile)) -> List(Breach) {
  list.filter_map(files, fn(file) {
    case ceiling(file.path) {
      Some(ceiling) -> over(file:, ceiling:)
      None -> Error(Nil)
    }
  })
}

fn ceiling(path: String) -> Option(Int) {
  case path == router {
    True -> Some(router_ceiling)
    False ->
      case
        string.starts_with(path, folder)
        && string.ends_with(path, "_step.gleam")
      {
        True -> Some(step_ceiling)
        False -> None
      }
  }
}

/// A breach at the first line past the ceiling. A file ends in a newline, so it has one line
/// per newline.
fn over(file file: SourceFile, ceiling ceiling: Int) -> Result(Breach, Nil) {
  let lines = list.length(string.split(file.text, "\n")) - 1
  case lines > ceiling {
    True ->
      Ok(Breach(
        path: file.path,
        line: ceiling + 1,
        rule: "the file has "
          <> int.to_string(lines)
          <> " lines, past its ceiling of "
          <> int.to_string(ceiling)
          <> ": put a feature's code in that feature's step module",
      ))
    False -> Error(Nil)
  }
}
