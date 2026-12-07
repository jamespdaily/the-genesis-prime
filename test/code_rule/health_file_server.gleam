//// The health-file rule: the health modules reach the file system only through
//// `simplifile.write`, which runs in the calling process (a raw write on a dirty IO thread),
//// and `prim_file:rename/2`, which does too, so a blocked file never holds the node's file
//// server. Every other file call goes through the file server, and measured with the file
//// server held, `read_file_info`, `filelib:ensure_path` and `file:rename` blocked while a raw
//// write did not.
////
//// ```
//// a file of the health folder ─▶ a `simplifile` function but `write`, or an Erlang
////                                `file`, `filelib` or `prim_file` function but
////                                `prim_file:rename/2` ─▶ a breach
//// ```
////
//// `prim_file:rename/2` is the one call of the three Erlang modules that is allowed, in an
//// Erlang file only: measured on OTP 29.1.3 with `file_server_2` suspended, it returned while
//// `file:rename/2` (which `simplifile.rename` calls) waited, because it runs in the caller, on
//// a dirty IO thread, and asks no process (the file server's own handler calls the same
//// function, `file_server.erl:120-121`). `look_file_test` holds the test VM's own file server
//// and shows a write that renames completes ("a write completes while the node's file server
//// is held"). A Gleam external to it is a breach: its result is `ok`, which no Gleam type
//// holds.
////
//// The Gleam side reads references to `simplifile` however it is imported (its name, an alias,
//// or an unqualified import under its alias) and `@external(erlang, ...)` attributes to the
//// three Erlang modules. The Erlang side reads calls and fun references with Erlang's own
//// scanner. A call made through `apply` or an `-import` attribute is not read.

import code_rule/erlang_calls.{Target}
import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/int
import gleam/list
import gleam/string

/// The folder the rule judges.
pub const folder = "src/genesis_prime/platform/health/"

/// The Erlang modules whose functions go through the file server.
pub const erlang_modules = ["file", "filelib", "prim_file"]

/// The one `simplifile` function the health modules may use.
pub const allowed = "write"

/// The one call of the Erlang modules an Erlang file of the health folder may make.
pub const allowed_call = Target(module: "prim_file", function: "rename")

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
  |> without_each(allowed_lines(file))
  |> list.map(fn(line) { Breach(path: file.path, line:, rule: rule_name) })
}

/// The line of each call or fun reference of `allowed_call`. Text that does not scan gives the
/// line where it stops from every question, so it is told by the question of no target (which
/// gives nothing for text that scans), and then no call is allowed: the text is never passed
/// unread.
fn allowed_lines(file: SourceFile) -> List(Int) {
  case erlang_calls.lines(file.text, []) {
    [] -> erlang_calls.lines(file.text, [allowed_call])
    _stops -> []
  }
}

/// `lines` without one occurrence of each line of `allowed`, so a line that holds an allowed
/// call and another call of the modules still has the other as a breach.
fn without_each(lines: List(Int), allowed allowed: List(Int)) -> List(Int) {
  list.fold(allowed, lines, fn(left, line) {
    case list.split_while(left, fn(found) { found != line }) {
      #(before, [_, ..after]) -> list.append(before, after)
      #(_, []) -> left
    }
  })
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
  syntax.references_where(module:, from: ["simplifile"], accepts: fn(name) {
    !syntax.is_constructor(name) && name != allowed
  })
  |> list.map(fn(reference) {
    breach(file, syntax.location_of(reference).start)
  })
}

/// Each function that is an external to a function of the Erlang modules of the file server.
fn external_functions(file: SourceFile, module: glance.Module) -> List(Breach) {
  syntax.external_starts(module:, accepts: fn(external) {
    list.contains(erlang_modules, external.0)
  })
  |> list.map(fn(start) { breach(file, start) })
}

fn breach(file: SourceFile, byte_offset: Int) -> Breach {
  Breach(
    path: file.path,
    line: syntax.line_of(file.text, byte_offset),
    rule: rule_name,
  )
}
