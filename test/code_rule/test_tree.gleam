//// The test-tree rule: the tests mirror the code. A test module sits in the folder of the code
//// it tests, so a person looking for a module's tests finds them beside its place in the tree.
////
//// ```
//// tracked paths ──► test modules ──► folder of each ──► a code folder, or a listed group?
////                   code folders ◄── src/genesis_prime and dev, every folder holding a file
////                                    │
////                                    ▼ else one breach
//// the code rules' lists ──► each `"test/...gleam"` literal ──► a tracked file, else one breach
//// ```
////
//// - A test module loose under `test/` is a breach; the runner `genesis_prime_test` (the module
////   `gleam test` starts) is the one exception.
//// - A test module's folders each name a folder of `src/genesis_prime` (a level, then a topic)
////   or of `dev` (`tools`, `bots`, `load`, then a topic), or the module sits in a group that
////   mirrors no code: `code_rule`, `support`, `priv/migrations`, `scripts/...`.
//// - `fixture/` and `wire_recording/` hold data read by path and no module, so a module there
////   is a breach.
//// - A string literal of a code rule (a module of `test/code_rule` that is no test) that names a
////   `test/` Gleam or Erlang file names a tracked file, so a moved file cannot leave a list or a
////   loader path pointing at nothing.

import code_rule/source.{type Breach, type SourceFile, Breach}
import gleam/list
import gleam/set
import gleam/string

/// The module `gleam test` starts; the one test module that sits loose under `test/`.
const runner = "test/genesis_prime_test.gleam"

/// The folders of `test/` that mirror no code, each with the path below `test/` a module's folder
/// must start with.
const groups = ["code_rule", "support", "priv/migrations", "scripts"]

/// The code roots: a folder below one of them is a folder a test may mirror.
const code_roots = ["src/genesis_prime/", "dev/"]

/// The test modules among `test_paths` that stand in the wrong place, one breach each, judged
/// against the folders of the tracked code paths (`code_paths`, any tracked path: those outside
/// the code roots are ignored).
pub fn misplaced(
  test_paths test_paths: List(String),
  code_paths code_paths: List(String),
) -> List(Breach) {
  let folders = code_folders(code_paths)
  list.filter_map(test_paths, fn(path) {
    case path == runner, folder_of(path) {
      True, _ -> Error(Nil)
      False, "" ->
        Ok(Breach(path:, line: 1, rule: "is a test module loose under test/"))
      False, folder ->
        case is_group(folder) || set.contains(folders, folder) {
          True -> Error(Nil)
          False ->
            Ok(Breach(
              path:,
              line: 1,
              rule: "is in test/"
                <> folder
                <> ", which names no folder of the code and no listed group",
            ))
        }
    }
  })
}

/// The test paths the files name in string literals that are no tracked file, one breach per
/// literal, on its line.
pub fn gone(
  files files: List(SourceFile),
  existing existing: List(String),
) -> List(Breach) {
  let tracked = set.from_list(existing)
  list.flat_map(files, fn(file) {
    string.split(file.text, "\n")
    |> list.index_map(fn(text, index) { #(index + 1, text) })
    |> list.filter(fn(line) { !string.starts_with(string.trim(line.1), "//") })
    |> list.flat_map(fn(line) {
      list.filter_map(literals(line.1), fn(literal) {
        case is_test_file(literal) && !set.contains(tracked, literal) {
          True ->
            Ok(Breach(
              path: file.path,
              line: line.0,
              rule: "names " <> literal <> ", which is no file",
            ))
          False -> Error(Nil)
        }
      })
    })
  })
}

fn is_test_file(literal: String) -> Bool {
  string.starts_with(literal, "test/")
  && {
    string.ends_with(literal, ".gleam") || string.ends_with(literal, ".erl")
  }
}

/// The text between each pair of quotes of a line.
fn literals(line: String) -> List(String) {
  string.split(line, "\"")
  |> list.index_map(fn(segment, index) { #(segment, index) })
  |> list.filter(fn(segment) { segment.1 % 2 == 1 })
  |> list.map(fn(segment) { segment.0 })
}

/// The folder of a test path below `test/`, "" for a loose module.
fn folder_of(path: String) -> String {
  dirname(string.remove_prefix(path, "test/"))
}

fn dirname(path: String) -> String {
  let segments = string.split(path, "/")
  list.take(segments, list.length(segments) - 1) |> string.join("/")
}

fn is_group(folder: String) -> Bool {
  list.any(groups, fn(group) {
    folder == group || string.starts_with(folder, group <> "/")
  })
}

/// Every folder, with each of its parents, that holds a tracked file below a code root.
pub fn code_folders(code_paths: List(String)) -> set.Set(String) {
  list.flat_map(code_roots, fn(root) {
    list.filter(code_paths, string.starts_with(_, root))
    |> list.flat_map(fn(path) {
      ancestors(string.split(dirname(string.remove_prefix(path, root)), "/"))
    })
  })
  |> set.from_list
}

/// `["a", "b", "c"]` gives `["a", "a/b", "a/b/c"]`.
fn ancestors(segments: List(String)) -> List(String) {
  list.index_map(segments, fn(_, index) {
    list.take(segments, index + 1) |> string.join("/")
  })
}
