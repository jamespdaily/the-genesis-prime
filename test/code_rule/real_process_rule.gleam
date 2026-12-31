//// The real-process rule: every test that starts a real process (a node, a
//// script run, a scratch `gleam build`) carries the tag `real_process`, whose
//// part of `./check` runs two at once and which the first test run skips, or
//// the tag `client_rows`, whose part runs alone. Any other tag alone is a breach,
//// and so is one of these beside a tag of another part, which would run the test twice.
////
//// ```
//// src, test, dev ──► the call graph, less the listed short calls
//// starters ────────► the functions that reach one ──► the tests of test/ among
////                                                     them ──► neither tag: breach
//// .erl files ──────► the functions that reach `open_port`, `os:cmd` or
////                    `peer:start` ──► each Gleam binding of one is a starter or
////                    listed, and each such call is bound
//// ```
////
//// - A starter is a function that starts a process (`starters`).
//// - A listed short call (`short_calls`) runs a program that ends at once, or
////   signals a process a starter made; the graph does not pass through it, and an
////   entry no test reaches is a breach.
//// - A tool call (`tool_calls`) is such a program of a `dev` tool no test reaches.
//// - A file that imports `shellout` holds a call of `shellout.command`, so no
////   other function of the package starts a process unseen.
////
//// The call graph is the whole-server rule's, with its limits: a function passed
//// through a module constant or a record field built elsewhere is not followed.
//// Neither is an Erlang start in the body of a macro or through `apply/3`.

import code_rule/erlang_calls
import code_rule/module_name
import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import code_rule/whole_server_rule.{type Found, type Key, type Starter, Starter}
import genesis_prime_test
import gleam/bool
import gleam/dict.{type Dict}
import gleam/list
import gleam/option
import gleam/set.{type Set}
import gleam/string

/// The functions that start a real process.
pub const starters: List(Starter) = [
  Starter("root/serving_node", "start"),
  Starter("root/serving_node", "start_node"),
  Starter("root/serving_node", "start_node_with"),
  Starter("support/fresh_node", "run"),
  Starter("support/fresh_node", "run_function"),
  Starter("load/load_run", "start_peer"),
  Starter("tools/dashboard/script", "run_with"),
  Starter("tools/dashboard/script", "run_to_end"),
  Starter("shellout", "command"),
  Starter("support/database_support", "run_command"),
]

/// A function that runs a program the rule does not count, and why.
pub type ShortCall {
  ShortCall(module: String, function: String, reason: String)
}

/// The short calls tests reach.
pub const short_calls: List(ShortCall) = [
  ShortCall("support/database_support", "psql", "psql, one statement or file"),
  ShortCall(
    "support/database_support",
    "sweep",
    "ps, once a run, before the databases of ended runs are dropped",
  ),
  ShortCall(
    "support/database_support",
    "settings_statements",
    "database_settings.sh, one psql query for each database a test makes",
  ),
  ShortCall(
    "support/database_support",
    "create_shared",
    "the migrated template every database test of a run shares: one build a run, paid by whichever test asks first",
  ),
  ShortCall(
    "support/database_support",
    "new_database_with_places",
    "apply_migrations.sh puts the places into a copy of the template: a few psql calls that end at once",
  ),
  ShortCall("platform/step/database_support_test", "ended_pid", "sh, one echo"),
  ShortCall(
    "support/database_support",
    "open_watcher",
    "one shell for the run, which waits for the VM to end and then drops its databases",
  ),
  ShortCall("code_rule/repository", "tracked_files", "git ls-files"),
  ShortCall("code_rule/rule_report_test", "head_commit", "git rev-parse"),
  ShortCall(
    "code_rule/rule_report",
    "fire",
    "rule_fire.sh appends one line on a breach",
  ),
  ShortCall("support/slot_pipe", "swap_file", "mkfifo"),
  ShortCall(
    "tools/table_generator",
    "format_in",
    "gleam format over the generated files",
  ),
  ShortCall("tools/dashboard_support", "os_process_alive", "kill -0"),
  ShortCall(
    "root/serving_node",
    "terminate",
    "kill -TERM to a node a starter made",
  ),
  ShortCall(
    "root/serving_node",
    "printed_before",
    "kill -KILL to a node a starter made that is too old",
  ),
]

/// The short calls of `dev` tools that no test reaches.
pub const tool_calls: List(ShortCall) = [
  ShortCall("tools/terrain_walk", "resident_bytes", "ps of the tool's own VM"),
  ShortCall(
    "tools/measure_start_memory",
    "start_sampler",
    "footprint of the tool's own VM, once a second",
  ),
]

/// The tags that put a test in a part that bounds what runs beside it.
const tags = ["real_process", "client_rows"]

const rule_path = "test/code_rule/real_process_rule.gleam"

/// The Erlang functions that start an operating-system process or a node.
const primitives = [
  #("erlang", "open_port"),
  #("os", "cmd"),
  #("peer", "start"),
  #("peer", "start_link"),
]

/// The one function of `shellout` that starts a process.
const shellout_command = #("shellout", "command")

/// The tests under `test/` that reach a starter without passing through a
/// listed short call, in file and line order.
pub fn real_process_tests(
  files files: List(SourceFile),
  short_calls short_calls: List(ShortCall),
) -> List(Found) {
  let graph =
    dict.drop(
      whole_server_rule.call_graph(files),
      list.map(short_calls, call_key),
    )
  let seeds = set.from_list(whole_server_rule.keys(starters))
  whole_server_rule.tests_among(
    files:,
    reached: whole_server_rule.reaching(graph:, seeds:),
  )
}

/// One breach for each test that reaches a starter and carries neither tag, or
/// one of them beside the tag of another part, at the line of its `pub fn`.
pub fn untagged_breaches(
  files files: List(SourceFile),
  short_calls short_calls: List(ShortCall),
) -> List(Breach) {
  let part_tags =
    genesis_prime_test.skipped_tags(get: fn(_) { Ok("1") }, arguments: [])
  use found <- list.filter_map(real_process_tests(files:, short_calls:))
  let breach = fn(why) {
    Ok(Breach(
      path: found.path,
      line: found.line,
      rule: found.name <> " starts a real process and " <> why,
    ))
  }
  let carried = list.filter(tags_of(files, found), list.contains(part_tags, _))
  case list.any(carried, list.contains(tags, _)), carried {
    False, _ -> breach("carries neither the tag real_process nor client_rows")
    True, [_, _, ..] ->
      breach("runs in more than one part: " <> string.join(carried, ", "))
    True, _ -> Error(Nil)
  }
}

/// The tags of a found test.
fn tags_of(files: List(SourceFile), found: Found) -> List(String) {
  let assert Ok(file) = list.find(files, fn(file) { file.path == found.path })
    as "a found test's file is among the files read"
  let assert Ok(definition) =
    list.find(syntax.parse(file).functions, fn(definition) {
      definition.definition.name == found.name
    })
    as "a found test is a function of its file"
  list.flat_map(definition.definition.body, syntax.tags_of)
}

/// One breach for each listed short call that no test reaches, so the list
/// cannot go stale.
pub fn stale_breaches(
  files files: List(SourceFile),
  short_calls short_calls: List(ShortCall),
) -> List(Breach) {
  let graph = whole_server_rule.call_graph(files)
  list.filter_map(short_calls, fn(call) {
    let reached =
      whole_server_rule.reaching(graph:, seeds: set.from_list([call_key(call)]))
    case whole_server_rule.tests_among(files:, reached:) {
      [] -> Ok(rule_breach(call, "is reached by no test"))
      [_, ..] -> Error(Nil)
    }
  })
}

/// One breach for each Gleam binding of a process primitive that is no starter
/// and is not listed, for each primitive call no Gleam function binds, for each
/// `shellout` import with no start in its file and for each tool call that binds
/// no primitive.
pub fn primitive_breaches(
  files files: List(SourceFile),
  erlang erlang: List(SourceFile),
  short_calls short_calls: List(ShortCall),
  tool_calls tool_calls: List(ShortCall),
) -> List(Breach) {
  let calls = erlang_graph(erlang)
  let starting =
    whole_server_rule.reaching(graph: calls, seeds: set.from_list(primitives))
  let bindings = list.flat_map(files, bindings_of)
  let starting_bindings =
    list.filter(bindings, fn(binding) { set.contains(starting, binding.target) })
  let accounted =
    list.append(short_calls, tool_calls)
    |> list.map(call_key)
    |> list.append(whole_server_rule.keys(starters))
    |> set.from_list
  let unaccounted =
    list.filter_map(starting_bindings, fn(binding) {
      case set.contains(accounted, binding.key) {
        True -> Error(Nil)
        False ->
          Ok(Breach(
            path: binding.path,
            line: binding.line,
            rule: binding.key.1
              <> " binds a process primitive and is neither a starter nor a listed short call",
          ))
      }
    })
  let bound =
    starting_bindings |> list.map(fn(binding) { binding.key }) |> set.from_list
  let unused_tool_calls =
    list.filter_map(tool_calls, fn(call) {
      case set.contains(bound, call_key(call)) {
        True -> Error(Nil)
        False -> Ok(rule_breach(call, "binds no process primitive"))
      }
    })
  list.flatten([
    unaccounted,
    unbound_breaches(erlang, calls, bindings),
    list.flat_map(files, shellout_breaches),
    unused_tool_calls,
  ])
}

/// A Gleam function bound to an Erlang one.
type Binding {
  Binding(path: String, line: Int, key: Key, target: Key)
}

fn bindings_of(file: SourceFile) -> List(Binding) {
  let module = whole_server_rule.module_of(file.path)
  list.flat_map(syntax.parse(file).functions, fn(definition) {
    let function = definition.definition
    list.map(syntax.erlang_externals(definition.attributes), fn(target) {
      Binding(
        path: file.path,
        line: syntax.line_of(file.text, function.location.start),
        key: #(module, function.name),
        target:,
      )
    })
  })
}

/// Each function of the Erlang files, by module and name, to what it calls or
/// refers to: a bare name of the file is the file's own function, any other bare
/// name `erlang`'s. Arities share a row.
fn erlang_graph(files: List(SourceFile)) -> Dict(Key, List(Key)) {
  use graph, file <- list.fold(files, dict.new())
  let module = module_name.module_name(file.path)
  let functions = erlang_calls.functions(file.text)
  let own = functions |> list.map(fn(function) { function.0 }) |> set.from_list
  use graph, #(name, references) <- list.fold(functions, graph)
  let called =
    list.map(references, fn(reference) { erlang_key(module, own, reference) })
  dict.upsert(graph, #(module, name), fn(before) {
    list.append(option.unwrap(before, []), called)
  })
}

fn erlang_key(
  module: String,
  own: Set(String),
  reference: erlang_calls.Reference,
) -> Key {
  case reference.module {
    "" ->
      case set.contains(own, reference.function) {
        True -> #(module, reference.function)
        False -> #("erlang", reference.function)
      }
    other -> #(other, reference.function)
  }
}

/// A breach at each primitive call whose function no Gleam binding reaches.
fn unbound_breaches(
  erlang: List(SourceFile),
  calls: Dict(Key, List(Key)),
  bindings: List(Binding),
) -> List(Breach) {
  let targets =
    bindings |> list.map(fn(binding) { binding.target }) |> set.from_list
  list.flat_map(erlang, fn(file) {
    let module = module_name.module_name(file.path)
    use #(name, references) <- list.flat_map(erlang_calls.functions(file.text))
    let lines =
      list.filter_map(references, fn(reference) {
        let key = erlang_key(module, set.new(), reference)
        case list.contains(primitives, key) {
          True -> Ok(reference.line)
          False -> Error(Nil)
        }
      })
    use <- bool.guard(when: list.is_empty(lines), return: [])
    let holder = set.from_list([#(module, name)])
    let callers = whole_server_rule.reaching(graph: calls, seeds: holder)
    case set.is_disjoint(callers, targets) {
      False -> []
      True ->
        list.map(lines, fn(line) {
          Breach(
            path: file.path,
            line:,
            rule: "a process primitive in "
              <> name
              <> ", which no Gleam function binds",
          )
        })
    }
  })
}

fn shellout_breaches(file: SourceFile) -> List(Breach) {
  let imported =
    syntax.import_offsets(file)
    |> list.filter(fn(found) { found.1 == shellout_command.0 })
  // The file's call-graph rows are read only where there is an import to judge.
  use <- bool.guard(when: list.is_empty(imported), return: [])
  let starts =
    whole_server_rule.call_graph([file])
    |> dict.values
    |> list.any(list.contains(_, shellout_command))
  case starts {
    True -> []
    False ->
      list.map(imported, fn(found) {
        Breach(
          path: file.path,
          line: syntax.line_of(file.text, found.0),
          rule: "imports shellout and calls no shellout.command, the one start the rule counts",
        )
      })
  }
}

fn call_key(call: ShortCall) -> Key {
  #(call.module, call.function)
}

fn rule_breach(call: ShortCall, why: String) -> Breach {
  Breach(
    path: rule_path,
    line: 1,
    rule: "the listed short call "
      <> call.module
      <> "."
      <> call.function
      <> " "
      <> why,
  )
}
