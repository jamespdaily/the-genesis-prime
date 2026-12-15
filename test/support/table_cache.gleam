//// The parsed game tables of a test VM, saved once on this machine and
//// loaded by the next VM. Parsing the client's files takes seconds in every VM
//// that starts, and the tables only change when a table file or the code that
//// reads them does.
////
//// A file is saved under a key: the digests of every source the tables depend on
//// (the table files, the compiled code of the loader and of what it reaches),
//// which the caller gives, and the name. The key is the file's name and is held in
//// the file as well. A file is loaded only when its key is the one asked for and
//// its bytes decode as saved tables; a missing file, another key or a corrupt file
//// builds the tables and saves them again, through a file of its own that is
//// renamed into place, so a VM that starts beside this one never reads half a
//// save. The tests' start-up uses it (`client_tables`); the server's own load
//// never does.

import filepath
import genesis_prime/data/table/loader/store
import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string
import simplifile
import support/genesis_home

/// How many saves of one name stay: the newest by use. A key in steady use (main's,
/// a branch's) outlives the saves of keys that were edited past.
const kept_saves = 3

/// The folder the saved tables are kept in, outside the repository: `table_cache`
/// under `GENESIS_HOME`, else under `~/.genesis-prime`.
pub fn directory() -> String {
  genesis_home.folder("table_cache")
}

/// The digest of the compiled code of every module of the project (`genesis_prime`,
/// `genesis_prime@...` and the dev modules `tools@...`, `bots@...`, `load@...`) and of the test modules `extra_modules` name: it
/// changes when any of that code does. Every module counts, not only those a load
/// calls, because a function passed as a value (`list.map(rows, row.parse)`) calls
/// into a module without naming it where a reader of the code can follow.
pub fn code_digest(extra_modules extra: List(String)) -> String {
  code_digest_in(folder: project_folder(), extra_modules: extra)
}

/// `code_digest` over the compiled files of `folder`.
@external(erlang, "table_cache_ffi", "code_digest")
pub fn code_digest_in(
  folder folder: String,
  extra_modules extra: List(String),
) -> String

/// The folder the project's compiled files are in.
@external(erlang, "table_cache_ffi", "project_folder")
fn project_folder() -> String

/// The tables `build` gives, from the file saved under `name` in `directory` when
/// that file was saved for this `key`; otherwise `build` runs and its tables are
/// saved for the next call. The tables are `build`'s own kind: on the caller's
/// heap, never stored.
pub fn load(
  name name: String,
  in directory: String,
  key key: List(String),
  build build: fn() -> store.Tables,
) -> store.Tables {
  let key_digest = digest_of(name:, key:)
  let file = directory <> "/" <> name <> "-" <> key_digest <> ".etf"
  case saved(file:, key_digest:) {
    Ok(tables) -> tables
    Error(Nil) -> {
      let tables = build()
      save(tables:, file:, key_digest:, name:, directory:)
      tables
    }
  }
}

fn digest_of(name name: String, key key: List(String)) -> String {
  string.join([name, ..key], "\n")
  |> bit_array.from_string
  |> crypto.hash(crypto.Sha256, _)
  |> bit_array.base16_encode
  |> string.slice(0, 32)
}

/// The tables in the file, when it holds this key's.
fn saved(
  file file: String,
  key_digest key_digest: String,
) -> Result(store.Tables, Nil) {
  use bytes <- result.try(
    simplifile.read_bits(file) |> result.replace_error(Nil),
  )
  use <- bool.guard(
    when: !bit_array.starts_with(bytes, <<key_digest:utf8, "\n":utf8>>),
    return: Error(Nil),
  )
  let assert Ok(saved) =
    bit_array.slice(
      bytes,
      bit_array.byte_size(bit_array.from_string(key_digest)) + 1,
      bit_array.byte_size(bytes)
        - bit_array.byte_size(bit_array.from_string(key_digest))
        - 1,
    )
    as "the file is longer than its key line"
  use saved <- result.map(decode(saved))
  touch(file)
  store.from_saved(saved)
}

/// Writes the file whole through one of its own and renames it into place, then
/// deletes the saves of this name but the newest few. A save that
/// cannot be written is not an error: the next VM builds again.
fn save(
  tables tables: store.Tables,
  file file: String,
  key_digest key_digest: String,
  name name: String,
  directory directory: String,
) -> Nil {
  let own = file <> "." <> unique() <> ".part"
  let written = {
    use _ <- result.try(simplifile.create_directory_all(directory))
    use _ <- result.try(simplifile.write_bits(
      own,
      bit_array.concat([
        <<key_digest:utf8, "\n":utf8>>,
        encode(store.to_saved(tables)),
      ]),
    ))
    simplifile.rename(own, file)
  }
  case written {
    Ok(Nil) -> remove_unused(name:, directory:, keep: file)
    Error(error) -> {
      io.println_error(
        "table cache: "
        <> file
        <> " not saved: "
        <> simplifile.describe_error(error),
      )
      delete(own)
    }
  }
}

/// Deletes a file; one that is not there or cannot be deleted stays, which only
/// leaves a file the cache's next save removes.
fn delete(path: String) -> Nil {
  simplifile.delete(path) |> result.unwrap(Nil)
}

/// Deletes the saves of this name but the `kept_saves` used last (a load touches
/// its file), never `keep`.
fn remove_unused(
  name name: String,
  directory directory: String,
  keep keep: String,
) -> Nil {
  let assert Ok(names) = simplifile.read_directory(directory)
    as "the table cache folder was just written to"
  let saves =
    list.filter_map(names, fn(other) {
      let path = filepath.join(directory, other)
      case string.starts_with(other, name <> "-") && path != keep {
        False -> Error(Nil)
        True ->
          simplifile.file_info(path)
          |> result.map(fn(info) { #(info.mtime_seconds, path) })
          |> result.replace_error(Nil)
      }
    })
  saves
  |> list.sort(fn(a, b) { int.compare(b.0, a.0) })
  |> list.drop(kept_saves - 1)
  |> list.each(fn(save) { delete(save.1) })
}

@external(erlang, "table_cache_ffi", "unique")
fn unique() -> String

/// Sets the file's time of use to now, which is what `remove_unused` orders by.
@external(erlang, "table_cache_ffi", "touch")
fn touch(file: String) -> Nil

@external(erlang, "table_cache_ffi", "encode")
fn encode(saved: store.Saved) -> BitArray

@external(erlang, "table_cache_ffi", "decode")
fn decode(bytes: BitArray) -> Result(store.Saved, Nil)
