//// The whole-table rule: a test tagged `real_tables` runs in the check's real-tables part on
//// every pull request, so it reads the few rows its rule needs from the fixture
//// (`fixture_tables`), not a whole client table.
////
//// ```
//// test tagged real_tables ──► calls client_tables.shared, every_table or
////   (or a helper it calls)     with_content_tables
////                                │
////        ┌───────────────────────┼──────────────────────────┐
////        ▼                       ▼                          ▼
////   after `whole_data.sweep`   a test on the named list   a breach, at the call
////   (the nightly run)          (`named_data_checks`)
//// ```
////
//// A load is allowed in a test of the named list, which holds data checks that run under 2 s
//// and each says why the real table is the thing checked, and in a test after its own
//// `whole_data.sweep(...)` call, which the world-data nightly runs and a pull request skips.
//// A listed test with no load left is a breach, so the list cannot go stale.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import code_rule/table_load_rule
import glance
import gleam/dict
import gleam/int
import gleam/list
import gleam/set

/// A test that may load a whole table, with the reason.
pub type NamedCheck {
  NamedCheck(path: String, test_name: String, reason: String)
}

const tag = "real_tables"

const loader_module = "support/client_tables"

/// The loads of a whole table, and `present`, the guard of a test that needs the client's
/// tables, which a test whose helper (in a support module) loads them also writes.
const whole_table_loaders = [
  "shared", "every_table", "with_content_tables", "present",
]

const sweep_module = "support/whole_data"

/// The tests that check the data itself and run in under 2 s.
pub fn named_data_checks() -> List(NamedCheck) {
  []
}

/// Every test of the files that carries the tag and loads a whole table (itself or through a
/// function of its module) outside the named list and before its `whole_data.sweep` call,
/// at the line of the first load; and every listed test that does not load one.
pub fn breaches(
  files files: List(SourceFile),
  named named: List(NamedCheck),
) -> List(Breach) {
  let found = list.flat_map(files, file_loads)
  let unlisted =
    list.filter_map(found, fn(load) {
      case
        list.any(named, fn(check) {
          check.path == load.path && check.test_name == load.test_name
        })
      {
        True -> Error(Nil)
        False ->
          Ok(Breach(
            path: load.path,
            line: load.line,
            rule: "the test `"
              <> load.test_name
              <> "` is tagged real_tables and loads a whole client table; read its rows from `fixture_tables`, or run it after `whole_data.sweep` if it checks the data itself",
          ))
      }
    })
  let stale =
    list.filter_map(named, fn(check) {
      case
        list.any(found, fn(load) {
          load.path == check.path && load.test_name == check.test_name
        })
      {
        True -> Error(Nil)
        False ->
          Ok(Breach(
            path: check.path,
            line: 1,
            rule: "the named data check `"
              <> check.test_name
              <> "` loads no whole table now (or is not tagged real_tables); take it off the list",
          ))
      }
    })
  list.append(unlisted, stale)
}

type Load {
  Load(path: String, test_name: String, line: Int)
}

fn file_loads(file: SourceFile) -> List(Load) {
  let module = syntax.parse(file)
  let functions =
    list.map(module.functions, fn(definition) {
      let alone = glance.Module(..module, functions: [definition])
      let loads =
        syntax.references_to(
          alone,
          from: [loader_module],
          named: whole_table_loaders,
        )
      let callees =
        list.filter_map(syntax.references(alone), fn(reference) {
          case reference {
            syntax.Unqualified(location:, name:) -> Ok(#(name, location))
            syntax.Qualified(..) -> Error(Nil)
          }
        })
      let sweeps =
        syntax.references_to(alone, from: [sweep_module], named: ["sweep"])
      #(
        definition.definition,
        list.map(loads, syntax.location_of),
        callees,
        sweeps,
      )
    })
  let calls =
    dict.from_list(
      list.map(functions, fn(function) {
        #(function.0.name, list.map(function.2, fn(call) { call.0 }))
      }),
    )
  let loading =
    table_load_rule.reaching(
      calls:,
      from: list.filter_map(functions, fn(function) {
        case function.1 {
          [_, ..] -> Ok(function.0.name)
          [] -> Error(Nil)
        }
      }),
    )
  let names =
    set.from_list(list.map(functions, fn(function) { function.0.name }))
  list.filter_map(functions, fn(function) {
    let #(definition, loads, callees, sweeps) = function
    let tagged =
      list.contains(list.flat_map(definition.body, syntax.tags_of), tag)
    let through =
      list.filter_map(callees, fn(call) {
        case set.contains(loading, call.0) && set.contains(names, call.0) {
          True -> Ok(call.1)
          False -> Error(Nil)
        }
      })
    let starts =
      list.append(loads, through)
      |> list.map(fn(span) { span.start })
      |> list.sort(int.compare)
    let sweep_starts =
      list.map(sweeps, fn(reference) { syntax.location_of(reference).start })
      |> list.sort(int.compare)
    case tagged, starts {
      True, [first, ..] ->
        case sweep_starts {
          [sweep, ..] if sweep < first -> Error(Nil)
          _ ->
            Ok(Load(
              path: file.path,
              test_name: definition.name,
              line: syntax.line_of(file.text, first),
            ))
        }
      _, _ -> Error(Nil)
    }
  })
}
