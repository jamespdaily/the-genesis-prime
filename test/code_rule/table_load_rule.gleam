//// The table-load rule: what a test does with the loader and its keys.
////
//// ```
//// OwnedKeys    ──► a test makes its keys with `owned_key`, so `owned_test.run` fails
////                  a body that ends with terms still stored under them
//// SharedTables ──► no test loads the client's real tables again: one load is shared
//// ```
////
//// A term left in the VM's literal area is room taken from every later test, and the area
//// is a fixed region that a run fills (`literal_alloc: Cannot allocate`).
////
//// `OwnedKeys`:
//// - every `store.new_key()` is a breach, whatever the module does with the key;
//// - `reference.new()` is a breach in a module that loads tables or writes content with the
////   store, where the reference is a load's key: a test's tables are a value on its own heap
////   (`store.read`, `store.edit`);
//// - every `store.store_under` is a breach: a stored load is held for the life of the VM, and
////   only the shared modules (`client_tables`, `fixture_tables`, `character_tables`) make one,
////   once for the run. `owned_key`, `owned_key_test` and `table_load_test` are not read for the
////   rules on keys. Modules are read one at a time.
////
//// `SharedTables`: a function of a test module that gets the client's table folder
//// (`client_tables.folder()`, or `genesis_prime.load_tables()`, which reads the same
//// folder) and reaches a table load (`load`, `read`, `load_for_server`, `read_more`,
//// `load_content_tables`, `genesis_prime.load_content()`) is a breach, one call away
//// through a function of the same module counting too. Only the lowest such function is
//// reported. `test/support/client_tables.gleam` is the one place allowed to load the client's
//// folder and `test/support/fixture_tables.gleam` the one for the client's rows kept as files.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/set.{type Set}
import gleam/string

/// One row of the rule's table.
pub type Rule {
  /// The rules on the keys a test makes.
  OwnedKeys
  /// The rule on loading the client's real tables.
  SharedTables
}

/// The breaches of the files under one row of the table, at their lines.
pub fn breaches(
  rule rule: Rule,
  files files: List(SourceFile),
) -> List(Breach) {
  case rule {
    OwnedKeys -> owned_key_breaches(files)
    SharedTables -> shared_table_breaches(files)
  }
}

/// The path of the one module that loads the client's real tables.
pub const loader_path = "test/support/client_tables.gleam"

/// The path of the one module that loads the client's rows kept as files.
pub const fixture_loader_path = "test/support/fixture_tables.gleam"

const folder_modules = ["support/client_tables", "support/fixture_tables"]

const folder_function = "folder"

pub const loading_modules = [
  "genesis_prime/root/table_loader/table",
  "genesis_prime/data/table/loader/store",
  "genesis_prime/root/table_loader/server_table",
]

pub const loading_functions = [
  "load", "read", "load_for_server", "read_more", "load_content_tables",
  "store_under",
]

const real_load_module = "genesis_prime"

const real_load_functions = ["load_tables", "load_content"]

/// Each function in the files, outside `test/support/client_tables.gleam` and
/// `test/support/fixture_tables.gleam`, that gets the client's or the fixture's table
/// folder and calls a table load, reported at the first load or call to a
/// function that loads, in order of line.
fn shared_table_breaches(files: List(SourceFile)) -> List(Breach) {
  files
  |> list.filter(fn(file) {
    file.path != loader_path && file.path != fixture_loader_path
  })
  |> list.flat_map(fn(file) {
    list.sort(file_breaches(file), fn(first, second) {
      int.compare(first.line, second.line)
    })
  })
}

/// What one function of a module does, as far as its own text shows.
type Function {
  Function(
    name: String,
    gets_folder: Bool,
    loads: List(glance.Span),
    callees: List(#(String, glance.Span)),
  )
}

fn file_breaches(file: SourceFile) -> List(Breach) {
  let module = syntax.parse(file)
  let functions = list.map(module.functions, describe(module, _))
  let names = set.from_list(list.map(functions, fn(function) { function.name }))
  let calls =
    dict.from_list(
      list.map(functions, fn(function) {
        #(function.name, list.map(function.callees, fn(call) { call.0 }))
      }),
    )
  let folders =
    reaching(
      calls:,
      from: list.filter_map(functions, fn(function) {
        case function.gets_folder {
          True -> Ok(function.name)
          False -> Error(Nil)
        }
      }),
    )
  let loaders =
    reaching(
      calls:,
      from: list.filter_map(functions, fn(function) {
        case function.loads {
          [_, ..] -> Ok(function.name)
          [] -> Error(Nil)
        }
      }),
    )
  let both = set.intersection(folders, loaders)
  list.filter_map(functions, fn(function) {
    let calls_one_below =
      list.any(function.callees, fn(call) {
        set.contains(both, call.0) && call.0 != function.name
      })
    case set.contains(both, function.name) && !calls_one_below {
      False -> Error(Nil)
      True ->
        case first_load(function:, loading: loaders, names:) {
          Ok(span) ->
            Ok(Breach(
              path: file.path,
              line: syntax.line_of(file.text, span.start),
              rule: "a function gets the client's or the fixture's table folder and loads tables from it; read the tables from `client_tables.shared()`, `client_tables.every_table()` or `fixture_tables.shared()`",
            ))
          Error(Nil) -> Error(Nil)
        }
    }
  })
}

/// The first place the function loads: a load of its own, or a call to a
/// function of the module that loads.
fn first_load(
  function function: Function,
  loading loading: Set(String),
  names names: Set(String),
) -> Result(glance.Span, Nil) {
  let calls =
    list.filter_map(function.callees, fn(call) {
      case set.contains(loading, call.0) && set.contains(names, call.0) {
        True -> Ok(call.1)
        False -> Error(Nil)
      }
    })
  list.append(function.loads, calls)
  |> list.sort(fn(first, second) { int.compare(first.start, second.start) })
  |> list.first
}

fn describe(
  module: glance.Module,
  definition: glance.Definition(glance.Function),
) -> Function {
  let function = definition.definition
  let alone = glance.Module(..module, functions: [definition])
  let real_loads =
    syntax.references_to(
      alone,
      from: [real_load_module],
      named: real_load_functions,
    )
  let folder =
    syntax.references_to(alone, from: folder_modules, named: [folder_function])
  let loads =
    syntax.references_to(alone, from: loading_modules, named: loading_functions)
  let callees =
    list.filter_map(syntax.references(alone), fn(reference) {
      case reference {
        syntax.Unqualified(location:, name:) -> Ok(#(name, location))
        syntax.Qualified(..) -> Error(Nil)
      }
    })
  Function(
    name: function.name,
    gets_folder: folder != [] || real_loads != [],
    loads: list.map(list.append(loads, real_loads), syntax.location_of),
    callees:,
  )
}

/// The names in `from` and every function that calls one of them, directly or
/// through other functions of the module.
pub fn reaching(
  calls calls: dict.Dict(String, List(String)),
  from names: List(String),
) -> Set(String) {
  grow(calls, set.from_list(names))
}

fn grow(
  calls: dict.Dict(String, List(String)),
  reached: Set(String),
) -> Set(String) {
  let larger =
    dict.fold(calls, reached, fn(acc, name, callees) {
      case list.any(callees, set.contains(reached, _)) {
        True -> set.insert(acc, name)
        False -> acc
      }
    })
  case set.size(larger) == set.size(reached) {
    True -> reached
    False -> grow(calls, larger)
  }
}

const shared_paths = [
  "test/support/client_tables.gleam", "test/support/fixture_tables.gleam",
  "test/support/character_tables.gleam",
]

const key_exempt_paths = [
  "test/support/owned_key.gleam", "test/data/table/owned_key_test.gleam",
  "test/root/table_loader/table_load_test.gleam",
]

const store_module = "genesis_prime/data/table/loader/store"

/// Each reference to the store's `new_key`, each to `reference.new` in a module
/// that loads tables or writes content terms with the store, and each to the
/// store's `store_under`, at the line of the reference.
fn owned_key_breaches(files: List(SourceFile)) -> List(Breach) {
  list.append(key_breaches(files), stored_load_breaches(files))
  |> list.sort(fn(first, second) {
    string.compare(first.path, second.path)
    |> order.break_tie(int.compare(first.line, second.line))
  })
}

fn stored_load_breaches(files: List(SourceFile)) -> List(Breach) {
  files
  |> list.filter(fn(file) { !list.contains(shared_paths, file.path) })
  |> list.flat_map(fn(file) {
    syntax.references_to(syntax.parse(file), from: [store_module], named: [
      "store_under",
    ])
    |> list.map(fn(reference) {
      Breach(
        path: file.path,
        line: syntax.line_of(file.text, syntax.location_of(reference).start),
        rule: "a test stores no load of its own: `store.read` and `store.edit` build its tables on its heap, and the shared modules (`client_tables`, `fixture_tables`, `character_tables`) store the values every test shares",
      )
    })
  })
}

fn key_breaches(files: List(SourceFile)) -> List(Breach) {
  files
  |> list.filter(fn(file) {
    !list.contains(shared_paths, file.path)
    && !list.contains(key_exempt_paths, file.path)
  })
  |> list.flat_map(fn(file) {
    let module = syntax.parse(file)
    let loads =
      syntax.references_to(
        module,
        from: loading_modules,
        named: loading_functions,
      )
    let content =
      syntax.references_to(module, from: [store_module], named: [
        "put_content",
        "put_shared_content",
      ])
    let references = case list.append(loads, content) {
      [] -> []
      [_, ..] ->
        syntax.references_to(module, from: ["gleam/erlang/reference"], named: [
          "new",
        ])
    }
    list.append(
      references,
      syntax.references_to(module, from: [store_module], named: ["new_key"]),
    )
    |> list.map(fn(reference) {
      Breach(
        path: file.path,
        line: syntax.line_of(file.text, syntax.location_of(reference).start),
        rule: "a test makes its content keys with `owned_key.new_key()` or `owned_key.new_fixture_key()`, so a body that ends with terms under them fails, and makes no key for a load: `store.read` and `store.edit` build its tables on its heap",
      )
    })
  })
}
