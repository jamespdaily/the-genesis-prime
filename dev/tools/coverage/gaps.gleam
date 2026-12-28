//// What the server leaves undone, as the coverage measure prints it.
////
//// ```
//// `src` and `dev`  ──▶  registry  ──▶  render  ──▶  the measure's section
//// ```
////
//// - The registry calls `gaps()` of every module of `src` and `dev` that declares it, in the
////   order of the modules' names, so a module with gaps is on no list. It reads the source
////   from the repository's folder, where the measure and the tests run.
//// - `test/code_rule/gap_rule` reads the same declarations and fails a `gaps` function that
////   does not give `List(gap.Entry)`, which no compiler checks.
//// - The section holds the entries no other section of the measure prints: the engine
////   checklists, the later abilities, the press report, the items' uses and the left-out
////   parts keep printing what they print.
//// - The render groups the entries by area in the order each area is first met, and keeps
////   the entries' order within an area.

import genesis_prime/data/gap.{type Entry}
import glance
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/string
import simplifile

/// The name of the function a module lists its gaps in.
pub const function_name = "gaps"

/// Every module's entries, in the order of the modules' names.
pub fn registry() -> List(Entry) {
  once(fn() {
    ["src", "dev"]
    |> list.flat_map(declaring_modules)
    |> list.sort(string.compare)
  })
  |> list.flat_map(gaps_of)
}

/// The module names, found once in a run: a test asks for the registry once for each of
/// its rows, and the source does not change while it runs.
@external(erlang, "coverage_gaps_ffi", "once")
fn once(find: fn() -> List(String)) -> List(String)

/// The names of the modules under the folder that declare `gaps()`. The files are read and
/// parsed at once, since one after another they take over a second.
fn declaring_modules(folder: String) -> List(String) {
  let paths = case simplifile.get_files(folder) {
    Ok(paths) -> paths
    Error(why) ->
      panic as { folder <> " not listed: " <> simplifile.describe_error(why) }
  }
  let sources = list.filter(paths, string.ends_with(_, ".gleam"))
  at_once(sources, fn(path) { #(path, declares_gaps(path)) })
  |> list.filter_map(fn(source) {
    case source {
      #(path, True) ->
        Ok(
          path
          |> string.remove_prefix(folder <> "/")
          |> string.remove_suffix(".gleam"),
        )
      #(_, False) -> Error(Nil)
    }
  })
}

@external(erlang, "coverage_gaps_ffi", "at_once")
fn at_once(items: List(a), make: fn(a) -> b) -> List(b)

/// Whether the file declares `gaps()`. Only a file that writes its header is parsed, since
/// most do not.
fn declares_gaps(path: String) -> Bool {
  let text = case simplifile.read(path) {
    Ok(text) -> text
    Error(why) ->
      panic as { path <> " not read: " <> simplifile.describe_error(why) }
  }
  string.contains(text, "pub fn " <> function_name <> "()")
  && case glance.module(text) {
    Ok(module) -> declaration(module) != None
    Error(glance.UnexpectedEndOfInput) ->
      panic as { path <> " does not parse: its source ends too soon" }
    Error(glance.UnexpectedToken(position:, ..)) ->
      panic as {
        path
        <> " does not parse at byte "
        <> int.to_string(position.byte_offset)
      }
  }
}

/// The `pub fn gaps()` with no parameters that the module declares, when it does.
pub fn declaration(module: glance.Module) -> Option(glance.Function) {
  list.find_map(module.functions, fn(definition) {
    let function = definition.definition
    case
      function.name == function_name
      && function.publicity == glance.Public
      && function.parameters == []
    {
      True -> Ok(function)
      False -> Error(Nil)
    }
  })
  |> option.from_result
}

/// What `gaps()` of the module with this name, such as `bots/quest_walk`, gives.
@external(erlang, "coverage_gaps_ffi", "gaps_of")
pub fn gaps_of(module: String) -> List(Entry)

/// The section: a first line with the counts, then each area with a bullet for each of
/// its entries, or a line saying there are none when the list is empty.
pub fn render(entries entries: List(Entry)) -> String {
  let heading = "Gaps the server has: "
  case entries {
    [] -> heading <> "no gaps"
    [_, ..] -> {
      let areas = list.unique(list.map(entries, fn(entry) { entry.area }))
      string.join(
        [
          heading
            <> int.to_string(list.length(entries))
            <> " entries in "
            <> int.to_string(list.length(areas))
            <> " areas",
          ..list.map(areas, fn(area) { area_lines(entries:, area:) })
        ],
        "\n",
      )
    }
  }
}

/// An area's heading and a bullet for each of its entries.
fn area_lines(entries entries: List(Entry), area area: String) -> String {
  let bullets =
    list.filter_map(entries, fn(entry) {
      case entry.area == area {
        True -> Ok("- " <> entry.missing)
        False -> Error(Nil)
      }
    })
  string.join([area <> ":", ..bullets], "\n")
}

/// The words a change-log sentence uses, which a sentence of what the code does leaves out.
const change_log_words = ["now", "yet", "no longer", "used to", "so far"]

/// What is wrong with the entries, one line each: an area or a sentence that is empty or
/// only white space, a sentence that holds a change-log word, and an entry listed twice. A
/// breach stops the measure with exit code 1.
pub fn breaches(entries entries: List(Entry)) -> List(String) {
  let blank =
    list.filter_map(entries, fn(entry) {
      case string.trim(entry.area) == "" || string.trim(entry.missing) == "" {
        True -> Ok("a gap with no area or no sentence: " <> describe(entry))
        False -> Error(Nil)
      }
    })
  let change_log =
    list.filter_map(entries, fn(entry) {
      case
        list.any(change_log_words, fn(word) {
          words_contain(sentence: entry.missing, phrase: word)
        })
      {
        True -> Ok("a gap sentence with a change-log word: " <> describe(entry))
        False -> Error(Nil)
      }
    })
  let repeated =
    list.filter_map(list.unique(entries), fn(entry) {
      case list.count(entries, fn(other) { other == entry }) > 1 {
        True -> Ok("a gap listed twice: " <> describe(entry))
        False -> Error(Nil)
      }
    })
  list.flatten([blank, change_log, repeated])
}

/// Whether the sentence holds the phrase as whole words.
fn words_contain(sentence sentence: String, phrase phrase: String) -> Bool {
  let words = fn(text) {
    text
    |> string.lowercase
    |> string.replace(",", " ")
    |> string.replace(";", " ")
    |> string.replace(":", " ")
    |> string.replace(".", " ")
    |> string.split(" ")
    |> list.filter(fn(word) { word != "" })
    |> string.join(" ")
  }
  string.contains(" " <> words(sentence) <> " ", " " <> words(phrase) <> " ")
}

fn describe(entry: Entry) -> String {
  entry.area <> ": " <> entry.missing
}

/// The section over the real registry.
pub fn report() -> String {
  render(entries: registry())
}
