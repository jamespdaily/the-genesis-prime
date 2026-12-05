//// The health-file rule: the health modules reach the file system only through
//// `simplifile.write`, which runs in the calling process (a raw write on a dirty IO thread),
//// so a blocked file never holds the node's file server. Every other file call goes through
//// the file server, and measured with the file server held, `read_file_info`,
//// `filelib:ensure_path` and `file:rename` blocked while a raw write did not.
////
//// ```
//// a file of the health folder ─▶ a `simplifile` function but `write`, or an Erlang
////                                `file`, `filelib` or `prim_file` function ─▶ a breach
//// ```
////
//// The Gleam side reads references to `simplifile` however it is imported (its name, an alias,
//// or an unqualified import under its alias) and `@external(erlang, ...)` attributes to the
//// three Erlang modules. The Erlang side reads calls and fun references with Erlang's own
//// scanner. A call made through `apply` or an `-import` attribute is not read.

import code_rule/erlang_calls
import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/int
import gleam/list
import gleam/option
import gleam/string

/// The folder the rule judges.
pub const folder = "src/genesis_prime/platform/health/"

/// The Erlang modules whose functions go through the file server.
pub const erlang_modules = ["file", "filelib", "prim_file"]

/// The one `simplifile` function the health modules may use.
pub const allowed = "write"

const rule_name = "a health module's call of the file server"

/// The breaches of one file of the health folder: a `.gleam` file is read for `simplifile`
/// and externals, an `.erl` file for the calls themselves. A file outside the folder is not
/// judged.
pub fn breaches(file file: SourceFile) -> List(Breach) {
  case string.starts_with(file.path, folder) {
    False -> []
    True ->
      case string.ends_with(file.path, ".erl") {
        True -> erlang_breaches(file)
        False -> gleam_breaches(file)
      }
  }
}

fn erlang_breaches(file: SourceFile) -> List(Breach) {
  erlang_calls.module_lines(file.text, erlang_modules)
  |> list.map(fn(line) { Breach(path: file.path, line:, rule: rule_name) })
}

fn gleam_breaches(file: SourceFile) -> List(Breach) {
  let module = syntax.parse(file)
  list.append(
    simplifile_references(file, module),
    external_functions(file, module),
  )
  |> list.sort(fn(first, second) { int.compare(first.line, second.line) })
}

/// Each reference to a `simplifile` function but `allowed`.
fn simplifile_references(
  file: SourceFile,
  module: glance.Module,
) -> List(Breach) {
  let imports =
    list.filter_map(module.imports, fn(definition) {
      case definition.definition.module == "simplifile" {
        True -> Ok(definition.definition)
        False -> Error(Nil)
      }
    })
  let qualifiers =
    list.filter_map(imports, fn(import_) {
      option.to_result(syntax.import_name(import_), Nil)
    })
  let unqualified =
    imports
    |> list.flat_map(fn(import_) { import_.unqualified_values })
    |> list.filter(fn(value) {
      is_function(value.name) && value.name != allowed
    })
    |> list.map(fn(value) { option.unwrap(value.alias, value.name) })
  syntax.references(module)
  |> list.filter(fn(reference) {
    case reference {
      syntax.Qualified(qualifier:, name:, ..) ->
        list.contains(qualifiers, qualifier)
        && is_function(name)
        && name != allowed
      syntax.Unqualified(name:, ..) -> list.contains(unqualified, name)
    }
  })
  |> list.map(fn(reference) {
    breach(file, syntax.location_of(reference).start)
  })
}

/// Each function that is an external to a function of the Erlang modules of the file server.
fn external_functions(file: SourceFile, module: glance.Module) -> List(Breach) {
  list.flat_map(module.functions, fn(definition) {
    syntax.erlang_externals(definition.attributes)
    |> list.filter(fn(external) { list.contains(erlang_modules, external.0) })
    |> list.map(fn(_external) {
      breach(file, definition.definition.location.start)
    })
  })
}

/// Whether a name of a module's value is a function, not a constructor.
fn is_function(name: String) -> Bool {
  case string.first(name) {
    Ok(first) -> string.lowercase(first) == first
    Error(Nil) -> False
  }
}

fn breach(file: SourceFile, byte_offset: Int) -> Breach {
  Breach(
    path: file.path,
    line: syntax.line_of(file.text, byte_offset),
    rule: rule_name,
  )
}
