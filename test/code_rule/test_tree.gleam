//// The test-tree rule: the tests mirror the code. A test module sits in the folder of the code
//// it tests, so a person looking for a module's tests finds them beside its place in the tree.
////
//// ```
//// tracked paths ──► test modules, helpers ──► folder of each ──► a code folder, or a listed group?
////                   code folders ◄── src/genesis_prime, dev and scripts, every folder holding code
////                                    │
////                                    ▼ else one breach
//// the code rules' lists ──► each `"test/...gleam"` literal ──► a tracked file, else one breach
//// ```
////
//// - A test module loose under `test/` is a breach; the runner `genesis_prime_test` (the module
////   `gleam test` starts) is the one exception.
//// - A test module or helper (`.erl`, `.sh`) sits in a folder that names a folder of
////   `src/genesis_prime` (a level, then a topic) or of `dev` (`tools`, `bots`, `load`, then a
////   topic) or of `scripts`, each holding a file of code (a folder of only `.sql` does not count),
////   or directly in a group that mirrors no code: `code_rule`, `support`, `priv`,
////   `priv/migrations`.
//// - `fixture/` and `wire_recording/` hold data read by path and no module, so a module there
////   is a breach.
//// - A string literal of a code rule (a module of `test/code_rule` that is no test) that names a
////   `test/` Gleam or Erlang file names a tracked file, so a moved file cannot leave a list or a
////   loader path pointing at nothing.

import code_rule/source.{type Breach, type SourceFile, Breach}
import filepath
import gleam/list
import gleam/set
import gleam/string

/// The module `gleam test` starts; the one test module that sits loose under `test/`.
const runner = "test/genesis_prime_test.gleam"

/// The folders of `test/` that mirror no code; a module sits in one of them directly.
const groups = ["code_rule", "support", "priv", "priv/migrations", "scripts"]

/// A tree whose folders a test may mirror: its tracked directory, the path a test folder starts
/// with for it, and the file endings that count as code there (any file when empty). A folder of
/// only `.sql` files is data and mirrors nothing.
type CodeRoot {
  CodeRoot(
    directory: String,
    folder_prefix: String,
    code_suffixes: List(String),
  )
}

const code_roots = [
  CodeRoot("src/genesis_prime/", "", [".gleam", ".erl", ".mjs"]),
  CodeRoot("dev/", "", [".gleam", ".erl", ".mjs"]),
  CodeRoot("scripts/", "scripts/", []),
]

/// The misplaced test files of a whole tracked tree: every tracked `.gleam`, `.erl` and `.sh` file
/// under `test/` is judged, against the tracked code paths of the same tree.
pub fn misplaced_in_tree(tracked_paths: List(String)) -> List(Breach) {
  let test_paths =
    list.filter(tracked_paths, fn(path) {
      string.starts_with(path, "test/")
      && list.any([".gleam", ".erl", ".sh"], string.ends_with(path, _))
    })
  misplaced(test_paths:, code_paths: tracked_paths)
}

/// The test modules among `test_paths` that stand in the wrong place, one breach each, judged
/// against the folders of the tracked code paths (`code_paths`, any tracked path: those outside
/// the code roots are ignored). Erlang and shell helpers are judged by the same folder rule.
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
      list.filter_map(source.quoted(line.1), fn(literal) {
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

/// The folder of a test path below `test/`, "" for a loose module.
fn folder_of(path: String) -> String {
  filepath.directory_name(string.remove_prefix(path, "test/"))
}

fn is_group(folder: String) -> Bool {
  list.contains(groups, folder)
}

/// Every folder, with each of its parents, that holds a tracked file of code below a code root.
pub fn code_folders(code_paths: List(String)) -> set.Set(String) {
  list.flat_map(code_roots, fn(root) {
    list.filter(code_paths, fn(path) {
      string.starts_with(path, root.directory) && holds_code(root, path)
    })
    |> list.flat_map(fn(path) {
      string.remove_prefix(path, root.directory)
      |> filepath.directory_name
      |> string.split("/")
      |> ancestors
      |> list.filter(fn(folder) { folder != "" })
      |> list.map(fn(folder) { root.folder_prefix <> folder })
    })
  })
  |> set.from_list
}

fn holds_code(root: CodeRoot, path: String) -> Bool {
  root.code_suffixes == []
  || list.any(root.code_suffixes, string.ends_with(path, _))
}

/// `["a", "b", "c"]` gives `["a", "a/b", "a/b/c"]`.
fn ancestors(segments: List(String)) -> List(String) {
  list.index_map(segments, fn(_, index) {
    list.take(segments, index + 1) |> string.join("/")
  })
}
