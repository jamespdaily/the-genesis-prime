//// The folder one run of several named test files reads its tests from.
////
//// unitest parses every file under its test folder before it applies a file
//// name, about 10 s for the whole suite, and a run's start-up is 16 to 19 s
//// whatever it runs, so a builder names every file in one run. The folder is
//// a new one holding only a symlink to each named file, at the same path below
//// `test` (the folder ends in `test`, so the module names and the file names
//// unitest matches stay the same). It is named by a digest of the files, so
//// the same files reuse the same folder.

import filepath
import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/list
import gleam/result
import gleam/string
import simplifile

/// Why no folder was made: the named file is not there, or the folder could not be written.
pub type Refusal {
  NoSuchFile(name: String)
  FolderFailed(reason: simplifile.FileError)
}

/// The folder of links to `files` (each `test/...gleam`, resolved against
/// `root`), made under `into`; a file that is not there is a `NoSuchFile`
/// naming it, and nothing is made then.
pub fn directory(
  files files: List(String),
  root root: String,
  into base: String,
) -> Result(String, Refusal) {
  let files = list.unique(list.sort(files, string.compare))
  use _ <- result.try(
    list.try_each(files, fn(file) {
      case
        string.starts_with(file, "test/")
        && string.ends_with(file, ".gleam")
        && simplifile.is_file(root <> "/" <> file) == Ok(True)
      {
        True -> Ok(Nil)
        False -> Error(NoSuchFile(name: file))
      }
    }),
  )
  let directory =
    base
    <> "/"
    <> {
      string.join(files, "\n")
      |> bit_array.from_string
      |> crypto.hash(crypto.Sha256, _)
      |> bit_array.base16_encode
      |> string.slice(0, 16)
    }
    <> "/test"
  list.try_each(files, fn(file) {
    let link = directory <> string.drop_start(file, string.length("test"))
    use _ <- result.try(
      simplifile.create_directory_all(filepath.directory_name(link))
      |> result.map_error(FolderFailed),
    )
    case simplifile.create_symlink(to: root <> "/" <> file, from: link) {
      Ok(Nil) | Error(simplifile.Eexist) -> Ok(Nil)
      Error(reason) -> Error(FolderFailed(reason:))
    }
  })
  |> result.replace(directory)
}

/// The test files a run names: the files of `files_variable` (separated by
/// spaces), else the module of `--test` (`--test=a/b_test.name` or `--test` and
/// `a/b_test.name` as two arguments, which unitest reads from its test folder), else
/// one `test/x_test.gleam[:LINE]` argument. A run by tag names none, since it reads
/// every file for the tests it finds.
pub fn files_named(
  arguments arguments: List(String),
  files_variable files_variable: String,
) -> List(String) {
  let named =
    string.split(files_variable, " ") |> list.filter(fn(name) { name != "" })
  use <- bool.guard(
    when: list.any(arguments, string.starts_with(_, "--tag")),
    return: [],
  )
  case named, test_of(arguments) {
    [_, ..], _ -> named
    [], Ok(chosen) ->
      case string.split_once(chosen, ".") {
        Ok(#(module, _)) -> ["test/" <> module <> ".gleam"]
        Error(Nil) -> []
      }
    [], Error(Nil) ->
      list.map(arguments, fn(argument) {
        string.split_once(argument, ":")
        |> result.map(fn(parts) { parts.0 })
        |> result.unwrap(argument)
      })
      |> list.filter(fn(file) {
        string.starts_with(file, "test/") && string.ends_with(file, ".gleam")
      })
      |> list.take(1)
  }
}

/// What `--test` names: the value after `=` or the argument after it.
fn test_of(arguments: List(String)) -> Result(String, Nil) {
  case arguments {
    [] -> Error(Nil)
    ["--test", chosen, ..] -> Ok(chosen)
    [argument, ..rest] ->
      case string.remove_prefix(argument, "--test=") {
        chosen if chosen != argument -> Ok(chosen)
        _ -> test_of(rest)
      }
  }
}
