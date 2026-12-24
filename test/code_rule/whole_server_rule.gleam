//// The whole-server rule: every test that starts the server's listener or
//// application carries a `// Whole server: <why no lower layer holds it>` line
//// directly above its `pub fn` (above its doc lines, when it has any), and no
//// other function carries one. A whole-server
//// test runs real sockets and processes, so it is the slowest and the most repeated
//// kind; the line puts its reason at the test, so a new one is a line in its own
//// file and not an edit to a shared count.
////
//// ```
//// test files ──► call graph: each function ──► the functions it refers to
////                  (through imports, aliases and unqualified imports)
//// starters ────► the functions that reach one, grown until no more join
////                  │
////                  ▼ public `_test` functions among them
////           marker ──► the line above each is `// Whole server: <reason>`;
////                      a marker above any other function, or with no reason,
////                      is a breach
//// ```
////
//// - A starter is a function that starts the listener or the application: the
////   server's `start`, the application's three starts, the listener's
////   `supervised`, and the two functions of `serving_node` that start the
////   release in a fresh node by a module name given as a string, so no call
////   chain reaches the application from them. `missing_starters` refuses a
////   starter that is no public function of its module, so a rename cannot drop
////   tests from the rule unseen.
//// - A function refers to another by a qualified name, an unqualified import or
////   a name of its own module, as a call, a `use` or a value passed on. A name
////   written in a comment or a string is no reference, and a local binding
////   named like a module or function hides it (`syntax.bound_names`).
////
//// - The graph is built over every file given (the repository's `src`, `test`
////   and `dev`), so a test that starts the server through a function of `src` or
////   `dev` is found; only the tests of files under `test/` are counted.
////
//// What the rule does not catch: a test that starts a listener through a
//// function the graph cannot follow (a module name given as a string other than
//// the two node starters, a start in an Erlang file, a function passed by a
//// shorthand label `f(helper:)`, or a function held in a module constant); and a
//// local binding that shadows a function name in one function is read as the
//// local.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// A function that starts the server's listener or application.
pub type Starter {
  Starter(module: String, function: String)
}

/// The starters: each is a public function of its module.
pub const starters = [
  Starter("genesis_prime/root/server", "start"),
  Starter("genesis_prime/root/application", "start"),
  Starter("genesis_prime/root/application", "start_server"),
  Starter("genesis_prime/root/application", "start_server_unless_stopping"),
  Starter("genesis_prime/platform/socket/listener", "supervised"),
  Starter("root/serving_node", "start"),
  Starter("root/serving_node", "start_node"),
]

/// A test a rule found and where it is written.
pub type Found {
  Found(path: String, line: Int, name: String)
}

/// A function as its module's name and its own.
pub type Key =
  #(String, String)

const rule_path = "test/code_rule/whole_server_rule.gleam"

/// Each public function ending in `_test` that reaches a starter, in file and
/// line order.
pub fn whole_server_tests(files files: List(SourceFile)) -> List(Found) {
  let seeds = set.from_list(keys(starters))
  tests_among(files:, reached: reaching(graph: call_graph(files), seeds:))
}

/// The starters as the call graph's keys.
pub fn keys(starters: List(Starter)) -> List(Key) {
  list.map(starters, fn(starter) { #(starter.module, starter.function) })
}

/// Each function of the files, by module and name, to the functions it refers to,
/// each once. A file's rows are read once for the run, so the rules that follow
/// calls share them.
pub fn call_graph(files: List(SourceFile)) -> Dict(Key, List(Key)) {
  list.fold(files, dict.new(), fn(graph, file) {
    let rows = syntax.kept(kind: "referred", file:, make: rows_of)
    list.fold(rows, graph, fn(graph, row) { dict.insert(graph, row.0, row.1) })
  })
}

/// One file's rows of the call graph.
fn rows_of(file: SourceFile) -> List(#(Key, List(Key))) {
  let name = module_of(file.path)
  let module = syntax.parse(file)
  list.map(module.functions, fn(definition) {
    #(
      #(name, definition.definition.name),
      // Each once: the rows stay in memory for the run.
      list.unique(referred(name, module, definition.definition)),
    )
  })
}

/// Each public function of a file under `test/` ending in `_test` that is one
/// of `reached`, in file and line order.
pub fn tests_among(
  files files: List(SourceFile),
  reached reached: Set(Key),
) -> List(Found) {
  files
  |> list.filter(fn(file) { string.starts_with(file.path, "test/") })
  |> list.flat_map(fn(file) {
    let name = module_of(file.path)
    syntax.parse(file).functions
    |> list.filter(fn(definition) {
      let function = definition.definition
      function.publicity == glance.Public
      && string.ends_with(function.name, "_test")
      && set.contains(reached, #(name, function.name))
    })
    |> list.map(fn(definition) {
      Found(
        path: file.path,
        line: syntax.line_of(file.text, definition.definition.location.start),
        name: definition.definition.name,
      )
    })
  })
  |> list.sort(fn(a, b) {
    string.compare(a.path, b.path)
    |> order.break_tie(int.compare(a.line, b.line))
  })
}

/// The Gleam module a file holds: its path less the source folder (`src`,
/// `test` or `dev`) and the extension.
pub fn module_of(path: String) -> String {
  syntax.module_name(string.remove_prefix(path, "dev/"))
}

/// What a function may name: the module's own name, the function alone as a module, the
/// names it binds itself (which hide an import's or a function's), the module's imports and
/// its own functions.
pub type Scope {
  Scope(
    module_name: String,
    alone: glance.Module,
    hidden: List(String),
    imports: List(glance.Import),
    own: List(String),
  )
}

/// The scope of a function of a module.
pub fn scope_of(
  module_name module_name: String,
  module module: glance.Module,
  function function: glance.Function,
) -> Scope {
  Scope(
    module_name:,
    alone: glance.Module(..module, functions: [glance.Definition([], function)]),
    hidden: syntax.bound_names(function),
    imports: list.map(module.imports, fn(definition) { definition.definition }),
    own: list.map(module.functions, fn(definition) {
      definition.definition.name
    }),
  )
}

/// The function a call names, as module and name: through the module's imports (its alias or
/// last segment, or an unqualified import under its alias) and its own functions; a call of
/// anything else names none.
pub fn called_key(
  called called: syntax.Called,
  scope scope: Scope,
) -> Result(Key, Nil) {
  case called {
    syntax.CalledThroughVariable(variable:, label:) ->
      qualified_key(
        qualifier: variable,
        name: label,
        hidden: scope.hidden,
        imports: scope.imports,
      )
    syntax.CalledByName(name:) ->
      unqualified_key(
        name:,
        hidden: scope.hidden,
        imports: scope.imports,
        own: scope.own,
        module_name: scope.module_name,
      )
    syntax.CalledThroughField(..) | syntax.CalledOtherwise -> Error(Nil)
  }
}

/// The functions one function refers to, as module and name: through the
/// module's imports (its alias or last segment, or an unqualified import under
/// its alias) and its own functions.
fn referred(
  module_name: String,
  module: glance.Module,
  function: glance.Function,
) -> List(Key) {
  let scope = scope_of(module_name:, module:, function:)
  list.filter_map(syntax.references(scope.alone), fn(reference) {
    case reference {
      syntax.Qualified(qualifier:, name:, ..) ->
        qualified_key(
          qualifier:,
          name:,
          hidden: scope.hidden,
          imports: scope.imports,
        )
      syntax.Unqualified(name:, ..) ->
        unqualified_key(
          name:,
          hidden: scope.hidden,
          imports: scope.imports,
          own: scope.own,
          module_name:,
        )
    }
  })
}

/// The function `qualifier.name` names, unless a local binding hides the
/// qualifier.
fn qualified_key(
  qualifier qualifier: String,
  name name: String,
  hidden hidden: List(String),
  imports imports: List(glance.Import),
) -> Result(Key, Nil) {
  use <- bool.guard(list.contains(hidden, qualifier), Error(Nil))
  syntax.module_imported_as(imports:, qualifier:)
  |> result.map(fn(imported) { #(imported, name) })
}

/// The function a bare `name` names: an unqualified import first, else a
/// function of the module itself, unless a local binding hides the name.
fn unqualified_key(
  name name: String,
  hidden hidden: List(String),
  imports imports: List(glance.Import),
  own own: List(String),
  module_name module_name: String,
) -> Result(Key, Nil) {
  use <- bool.guard(list.contains(hidden, name), Error(Nil))
  case list.find_map(imports, unqualified_import(_, name)) {
    Ok(key) -> Ok(key)
    Error(Nil) ->
      case list.contains(own, name) {
        True -> Ok(#(module_name, name))
        False -> Error(Nil)
      }
  }
}

/// The function an import brings in unqualified under the name, if it does.
fn unqualified_import(
  import_: glance.Import,
  name: String,
) -> Result(Key, Nil) {
  list.find(import_.unqualified_values, fn(value) {
    option.unwrap(value.alias, value.name) == name
  })
  |> result.map(fn(value) { #(import_.module, value.name) })
}

/// The functions of a graph that reach a seed: the seeds, then every function
/// that refers to one, until no function joins.
pub fn reaching(
  graph graph: Dict(Key, List(Key)),
  seeds seeds: Set(Key),
) -> Set(Key) {
  let next =
    dict.fold(graph, seeds, fn(joined, key, referred) {
      case list.any(referred, set.contains(seeds, _)) {
        True -> set.insert(joined, key)
        False -> joined
      }
    })
  case set.size(next) == set.size(seeds) {
    True -> seeds
    False -> reaching(graph:, seeds: next)
  }
}

/// One breach for each whole-server test with no `// Whole server: <reason>` line
/// directly above it (above its doc lines, when it has any), for each marker above
/// a function that is no whole-server test, and for each marker with no reason
/// text, in file and line order. Only files under `test/` are read for markers.
pub fn marker_breaches(files files: List(SourceFile)) -> List(Breach) {
  let found =
    whole_server_tests(files:)
    |> list.group(fn(entry) { entry.path })
  files
  |> list.filter(fn(file) { string.starts_with(file.path, "test/") })
  |> list.flat_map(fn(file) {
    let lines = string.split(file.text, "\n")
    let tests =
      dict.get(found, file.path)
      |> result.unwrap([])
      |> list.map(fn(entry) { entry.line })
    // The line a test's marker must be on: the one above its doc lines.
    let above = fn(line) { doc_start(lines, line) - 1 }
    let markers = markers_of(file)
    let marker_lines =
      markers |> list.map(fn(marker) { marker.0 }) |> set.from_list
    let unmarked =
      list.filter_map(tests, fn(line) {
        case set.contains(marker_lines, above(line)) {
          True -> Error(Nil)
          False -> Ok(Breach(path: file.path, line:, rule: no_marker))
        }
      })
    let marked = list.map(tests, above) |> set.from_list
    let misplaced =
      list.filter_map(markers, fn(marker) {
        let #(line, reason) = marker
        case set.contains(marked, line), string.is_empty(reason) {
          False, _ -> Ok(Breach(path: file.path, line:, rule: no_listener))
          True, True -> Ok(Breach(path: file.path, line:, rule: no_reason))
          True, False -> Error(Nil)
        }
      })
    list.append(unmarked, misplaced)
    |> list.sort(fn(a, b) { int.compare(a.line, b.line) })
  })
}

/// The first line, counted from 1, of the doc lines (`///`) that end just above
/// the function at `line`; `line` itself when it has none.
fn doc_start(lines: List(String), line: Int) -> Int {
  let above =
    lines
    |> list.take(line - 1)
    |> list.reverse
    |> list.take_while(fn(text) { string.starts_with(string.trim(text), "///") })
  line - list.length(above)
}

const no_marker =
  "a whole-server test has no `// Whole server: <reason>` line directly above it"

const no_listener =
  "this `// Whole server:` marker is above no whole-server test"

const no_reason = "the `// Whole server:` marker gives no reason"

/// The marker lines of a file, each with its line number counted from 1 and the
/// reason after the colon, trimmed. A marker is a `//` comment (not a `///` doc
/// line) that starts `Whole server:`.
fn markers_of(file: SourceFile) -> List(#(Int, String)) {
  syntax.numbered_lines(file:)
  |> list.filter_map(fn(row) {
    let #(number, line) = row
    case string.trim(line) {
      "///" <> _ -> Error(Nil)
      "//" <> comment ->
        case string.trim_start(comment) {
          "Whole server:" <> reason -> Ok(#(number, string.trim(reason)))
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// One breach for each starter that is no public function of its module in the
/// files, so a rename cannot drop tests from the rule unseen.
pub fn missing_starters(files files: List(SourceFile)) -> List(Breach) {
  list.filter_map(starters, fn(starter) {
    let holds =
      list.any(files, fn(file) {
        syntax.module_name(file.path) == starter.module
        && list.any(syntax.parse(file).functions, fn(definition) {
          definition.definition.name == starter.function
          && definition.definition.publicity == glance.Public
        })
      })
    case holds {
      True -> Error(Nil)
      False ->
        Ok(Breach(
          path: rule_path,
          line: 1,
          rule: "the starter "
            <> starter.module
            <> "."
            <> starter.function
            <> " is no public function of its module",
        ))
    }
  })
}
