//// The file-lines rule: the character's rule file, each of its step modules and each module of
//// the quest bot hold no more lines than their ceiling, so a file that many features edit
//// cannot grow back.
////
//// ```
//// each file ──► character_rule.gleam ───────────► at most 2,000 lines
////               character/**/*_step.gleam ──────► at most 2,000 lines
////               dev/bots/tutorial_bot.gleam ────► at most 2,000 lines
////               dev/bots/route_bot/*.gleam ─────► at most 2,000 lines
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

const router_ceiling = 2000

const step_ceiling = 2000

const quest_bot = "dev/bots/tutorial_bot.gleam"

const quest_bot_folder = "dev/bots/route_bot/"

const quest_bot_ceiling = 2000

/// A breach for each file of the character that has more lines than its ceiling.
pub fn breaches(files files: List(SourceFile)) -> List(Breach) {
  list.filter_map(files, fn(file) {
    case ceiling(file.path) {
      Some(#(ceiling, remedy)) -> over(file:, ceiling:, remedy:)
      None -> Error(Nil)
    }
  })
}

/// The ceiling of the file and what to do past it, or none for a file with no ceiling.
fn ceiling(path: String) -> Option(#(Int, String)) {
  let quest_bot_module =
    path == quest_bot || string.starts_with(path, quest_bot_folder)
  let step =
    string.starts_with(path, folder) && string.ends_with(path, "_step.gleam")
  let feature = "put a feature's code in that feature's step module"
  case path == router, step, quest_bot_module {
    True, _, _ -> Some(#(router_ceiling, feature))
    False, True, _ -> Some(#(step_ceiling, feature))
    False, False, True ->
      Some(#(
        quest_bot_ceiling,
        "put the code in the module of the quest bot with its job",
      ))
    False, False, False -> None
  }
}

/// A breach at the first line past the ceiling. A file ends in a newline, so it has one line
/// per newline.
fn over(
  file file: SourceFile,
  ceiling ceiling: Int,
  remedy remedy: String,
) -> Result(Breach, Nil) {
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
          <> ": "
          <> remedy,
      ))
    False -> Error(Nil)
  }
}
