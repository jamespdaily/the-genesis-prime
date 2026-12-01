//// The saved form of the parsed game tables a test VM reuses (`table_cache`).
////
//// Expected values and their sources:
//// - the saved tables equal the parsed ones whole, so a test that reads the
////   client's tables reads the same data either way: this file's own rule.
//// - a saved file is trusted only for the key it was saved for (the digest of
////   the table files, of the loader's code): any other, a missing file or a
////   corrupt one is rebuilt and saved again.

import genesis_prime/data/table/class
import genesis_prime/data/table/loader/store
import gleam/erlang/process
import gleam/list
import simplifile
import support/client_tables
import support/planted_table.{Integer}
import support/table_cache
import tools/owned_test
import unitest

pub fn a_saved_table_cache_loads_the_same_tables_as_the_client_files_test() -> Nil {
  // deadline: two parses of the server's client tables (about 3 s each) and one load of the saved form (about 1 s) measured on a quiet machine; 60 s covers a loaded one
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  use directory <- planted_table.with_folder("/tmp")
  let fresh = client_tables.parsed_server_tables()
  // The first call saves what it is given; the second must load the saved file
  // and never build.
  let _saved =
    client_tables.saved_server_tables(in: directory, build: fn() { fresh })
  let loaded =
    client_tables.saved_server_tables(in: directory, build: fn() {
      panic as "the saved tables were not used"
    })
  assert loaded == fresh
}

fn planted_class_tables(folder: String) -> store.Tables {
  let assert Ok(tables) =
    store.read(
      from: folder,
      entries: [class.entry()],
      requirements: [],
      derivations: [],
    )
    as "the planted class table loads"
  tables
}

fn class_file(ids: List(Int)) -> List(#(String, BitArray)) {
  [
    planted_table.file(
      schema: class.schema,
      rows: list.map(ids, fn(id) {
        planted_table.row(class.schema, [#("ID", Integer(id))])
      }),
    ),
  ]
}

pub fn a_changed_table_source_rebuilds_the_saved_cache_test() -> Nil {
  // Deadline: seven loads of one planted table and some small files, well under
  // 1 s; 10 s is far more than 3 times that.
  use <- owned_test.run(10_000)
  use directory <- planted_table.with_folder("/tmp")
  let builds = process.new_subject()
  let load = fn(files: List(#(String, BitArray)), code: String) {
    use folder <- planted_table.in_folder(files)
    let key = [
      planted_table.digest_of_read(files:, entries: [class.entry()]),
      code,
    ]
    table_cache.load(name: "class", in: directory, key:, build: fn() {
      process.send(builds, Nil)
      planted_class_tables(folder)
    })
  }
  let built = fn() { drained(builds, 0) }
  // Nothing saved: built. The same source: not built again.
  let first = load(class_file([1, 2]), "code one")
  assert built() == 1
  assert load(class_file([1, 2]), "code one") == first
  assert built() == 0
  // A table file changed: built, and the new source is reused after.
  let more_rows = load(class_file([1, 2, 3]), "code one")
  assert built() == 1
  assert more_rows != first
  assert load(class_file([1, 2, 3]), "code one") == more_rows
  assert built() == 0
  // The loader's code changed: built.
  let new_code = load(class_file([1, 2, 3]), "code two")
  assert built() == 1
  assert new_code == more_rows
  // The saved file gone: built again, and saved.
  let assert Ok(files) = simplifile.read_directory(directory)
  list.each(files, fn(file) {
    let assert Ok(Nil) = simplifile.delete(directory <> "/" <> file)
  })
  assert load(class_file([1, 2, 3]), "code two") == new_code
  assert built() == 1
  assert load(class_file([1, 2, 3]), "code two") == new_code
  assert built() == 0
  // The saved file corrupt: built, never trusted, and saved whole again.
  let assert Ok(files) = simplifile.read_directory(directory)
  list.each(files, fn(file) {
    let assert Ok(Nil) =
      simplifile.write(directory <> "/" <> file, "not a term")
  })
  let rebuilt = load(class_file([1, 2, 3]), "code two")
  assert built() == 1
  assert rebuilt == planted_class_tables_of(class_file([1, 2, 3]))
  assert load(class_file([1, 2, 3]), "code two") == rebuilt
  assert built() == 0
}

/// How many builds have run since the last count.
fn drained(builds: process.Subject(Nil), count: Int) -> Int {
  case process.receive(builds, 0) {
    Ok(Nil) -> drained(builds, count + 1)
    Error(Nil) -> count
  }
}

fn planted_class_tables_of(files: List(#(String, BitArray))) -> store.Tables {
  use folder <- planted_table.in_folder(files)
  planted_class_tables(folder)
}

@external(erlang, "table_cache_ffi", "plant_module")
fn plant_module(folder: String, name: String, source: String) -> Nil

pub fn a_changed_module_reached_only_through_a_passed_function_changes_the_code_digest_test() -> Nil {
  // Deadline: compiles four small modules and digests them, well under 1 s.
  use <- owned_test.run(10_000)
  use folder <- planted_table.with_folder("/tmp")
  // `genesis_prime@a` passes `genesis_prime@b:f` as a value and never calls it,
  // so no import names it.
  plant_module(
    folder,
    "genesis_prime@a",
    "-export([a/0]). a() -> lists:map(fun 'genesis_prime@b':f/1, [1]).",
  )
  plant_module(folder, "genesis_prime@b", "-export([f/1]). f(X) -> X + 1.")
  plant_module(folder, "other_module", "-export([f/1]). f(X) -> X + 1.")
  let digest = fn(extra) {
    table_cache.code_digest_in(folder:, extra_modules: extra)
  }
  let before = digest([])
  assert digest([]) == before
  plant_module(folder, "genesis_prime@b", "-export([f/1]). f(X) -> X + 2.")
  let after = digest([])
  assert after != before
  // A module that is not the project's counts only when it is named.
  plant_module(folder, "other_module", "-export([f/1]). f(X) -> X + 3.")
  assert digest([]) == after
  let named = digest(["other_module"])
  assert named != after
}

pub fn only_the_newest_saves_of_a_name_stay_test() -> Nil {
  // Deadline: six loads of one planted table, well under 1 s.
  use <- owned_test.run(10_000)
  use directory <- planted_table.with_folder("/tmp")
  let files = class_file([1])
  use folder <- planted_table.in_folder(files)
  list.each(["1", "2", "3", "4", "5", "6"], fn(code) {
    table_cache.load(name: "class", in: directory, key: [code], build: fn() {
      planted_class_tables(folder)
    })
  })
  let assert Ok(saved) = simplifile.read_directory(directory)
  assert list.length(saved) == 3
}
