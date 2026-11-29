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

import envoy
import filepath
import genesis_prime/table/loader/store
import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/erlang/atom.{type Atom}
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string
import simplifile

/// How long a save of another key stays before it is deleted: a branch that built
/// its own saves a moment ago still has them.
const unused_seconds = 86_400

/// The folder the saved tables are kept in, outside the repository: `table_cache`
/// under `GENESIS_HOME`, else under `~/.genesis-prime`.
pub fn directory() -> String {
  case envoy.get("GENESIS_HOME") {
    Ok(home) -> home <> "/table_cache"
    Error(Nil) -> {
      let assert Ok(home) = envoy.get("HOME")
        as "neither GENESIS_HOME nor HOME is set"
      home <> "/.genesis-prime/table_cache"
    }
  }
}

/// The digest of the compiled code of the modules `roots` name (as the VM knows
/// them, `genesis_prime@table@loader@server_table`) and of every module of the
/// project they call, followed through each module's imports: it changes when
/// any of that code does and not when other code does.
@external(erlang, "table_cache_ffi", "code_digest")
pub fn code_digest(roots roots: List(String)) -> String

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
      string.byte_size(key_digest) + 1,
      bit_array.byte_size(bytes) - string.byte_size(key_digest) - 1,
    )
    as "the file is longer than its key line"
  decode(saved) |> result.map(store.from_saved)
}

/// Writes the file whole through one of its own and renames it into place, then
/// deletes the saves of this name that were not used for a day. A save that
/// cannot be written is not an error: the next VM builds again.
fn save(
  tables tables: store.Tables,
  file file: String,
  key_digest key_digest: String,
  name name: String,
  directory directory: String,
) -> Nil {
  let own = file <> "." <> int.to_string(unique()) <> ".part"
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
/// leaves a file the cache's next save removes after a day.
fn delete(path: String) -> Nil {
  simplifile.delete(path) |> result.unwrap(Nil)
}

fn remove_unused(
  name name: String,
  directory directory: String,
  keep keep: String,
) -> Nil {
  let now = now_seconds()
  let assert Ok(names) = simplifile.read_directory(directory)
    as "the table cache folder was just written to"
  list.each(names, fn(other) {
    let path = filepath.join(directory, other)
    let unused =
      simplifile.file_info(path)
      |> result.map(fn(info) { now - info.mtime_seconds > unused_seconds })
      |> result.unwrap(False)
    case path != keep && string.starts_with(other, name <> "-") && unused {
      True -> delete(path)
      False -> Nil
    }
  })
}

@external(erlang, "table_cache_ffi", "unique")
fn unique() -> Int

@external(erlang, "os", "system_time")
fn system_time(unit: Atom) -> Int

fn now_seconds() -> Int {
  system_time(atom.create("second"))
}

@external(erlang, "table_cache_ffi", "encode")
fn encode(saved: store.Saved) -> BitArray

@external(erlang, "table_cache_ffi", "decode")
fn decode(bytes: BitArray) -> Result(store.Saved, Nil)
