//// The saved form of the parsed game tables a test VM reuses (`table_cache`).
////
//// Expected values and their sources:
//// - the saved tables equal the parsed ones whole, so a test that reads the
////   client's tables reads the same data either way: this file's own rule.
//// - a saved file is trusted only for the key it was saved for (the digest of
////   the table files, of the loader's code): any other, a missing file or a
////   corrupt one is rebuilt and saved again.

import client_tables
import genesis_prime/table/class
import genesis_prime/table/loader/server_table
import genesis_prime/table/loader/store
import gleam/erlang/process
import gleam/list
import owned_test
import planted_table.{Integer}
import simplifile
import table_cache
import unitest

pub fn a_saved_table_cache_loads_the_same_tables_as_the_client_files_test() -> Nil {
  // Deadline: two reads of the server's client tables (about 3 s each) and one
  // load of the saved form (about 1 s); 60 s covers a loaded machine.
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  use directory <- planted_table.with_folder("/tmp")
  let parse = fn() {
    let assert Ok(tables) = server_table.read(from: client_tables.folder())
      as "the client's tables parse"
    tables
  }
  let fresh = parse()
  // The first call parses and saves; the second must load the saved file and
  // never parse.
  let _saved =
    table_cache.load(name: "server", in: directory, key: ["same"], build: fn() {
      fresh
    })
  let loaded =
    table_cache.load(name: "server", in: directory, key: ["same"], build: fn() {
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
  let _ = load(class_file([1, 2, 3]), "code one")
  assert built() == 1
  let _ = load(class_file([1, 2, 3]), "code one")
  assert built() == 0
  // The loader's code changed: built.
  let _ = load(class_file([1, 2, 3]), "code two")
  assert built() == 1
  // The saved file gone: built again, and saved.
  let assert Ok(files) = simplifile.read_directory(directory)
  list.each(files, fn(file) {
    let assert Ok(Nil) = simplifile.delete(directory <> "/" <> file)
  })
  let _ = load(class_file([1, 2, 3]), "code two")
  assert built() == 1
  let _ = load(class_file([1, 2, 3]), "code two")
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
  let _ = load(class_file([1, 2, 3]), "code two")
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
