//// The pong-barrier rule: a whole-server test module (one that imports `login_support` or
//// `game_wire_support`) reads no pong with `game_client.read_until_pong` or `read_through_pong`
//// outside a function on the list. A pong proves only that the connection took what the test
//// sent, not that another process's news has arrived, and a test that treated it as proof
//// failed at random when that news took one more hop (`game_wire_support.read_settled` waits
//// for it). The list holds the functions not yet moved, and can only shrink.
////
//// ```
//// test module ──► imports login_support or game_wire_support, and is not game_wire_support?
////                   each pong read, by the function it is in
////                     on the list ─► passes        not on it ─► breach at the read
//// the list ──► a row for a function that reads no pong (moved, renamed, gone) ─► breach at the row
////              more than `most_rows` rows, a repeated row, a row out of order  ─► breach at the row
//// ```
////
//// - The list (`list_path`) holds one `module function` row per function, sorted, one row each:
////   the function that holds the read, a test or a helper, in its module as `syntax.module_name`
////   writes it. Moving a function onto the settled read takes its row off the list, and the
////   row of a function that no longer reads a pong is a breach, so no row stays as slack.
//// - `most_rows` is the list's length now: a read added to a new function has no row to take.
////   Cutting rows lowers it in the same change.
//// - `game_wire_support`, where the settled read is made of pongs, and `game_wire_settled_test`,
////   which shows what a pong read misses, are not read.
////
//// What the rule does not read: `game_client.read_until`, which names its frame, and the pongs
//// the bots in `dev` read inside themselves.

import code_rule/list_file
import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import gleam/int
import gleam/list
import gleam/order
import gleam/string

/// A function on the list: its module (as `syntax.module_name` writes it), its name, and its
/// row's line of the list file (from 1).
pub type Listed {
  Listed(module: String, function: String, line: Int)
}

/// The list of functions that may still read a pong.
pub const list_path = "test/code_rule/pong_barriers.txt"

/// The most rows the list may hold: its length now.
pub const most_rows = 45

/// The modules the settled read is made and tried in, whose pongs are the read itself.
const primitive_modules = ["game_wire_support", "game_wire_settled_test"]

/// The modules that make a test module a whole-server one.
const whole_server_modules = ["login_support", "game_wire_support"]

/// The functions of `game_client` that read to a pong.
const pong_reads = ["read_until_pong", "read_through_pong"]

/// The list as its file writes it: `module function` on each line.
pub fn parse_list(text text: String) -> List(Listed) {
  list_file.pairs(text:, what: "is not module and function")
  |> list.map(fn(row) { Listed(module: row.0, function: row.1, line: row.2) })
}

/// One pong read: the module and function it is in, and where it is written.
type Read {
  Read(module: String, function: String, path: String, line: Int)
}

/// Each pong read in a whole-server test module outside the list, each row of the list that
/// no pong read answers, and the faults of the list itself.
pub fn breaches(
  files files: List(SourceFile),
  listed listed: List(Listed),
  most_rows most_rows: Int,
) -> List(Breach) {
  let reads = list.flat_map(files, reads_of)
  let unlisted =
    list.filter(reads, fn(read) {
      !list.any(listed, fn(row) {
        row.module == read.module && row.function == read.function
      })
    })
    |> list.map(fn(read) {
      Breach(
        path: read.path,
        line: read.line,
        rule: "a pong read in a whole-server test module: read with `game_wire_support.read_settled`, which waits for the processes that read the clock, or `await_settled` for a named frame",
      )
    })
  let stale =
    list.filter(listed, fn(row) {
      !list.any(reads, fn(read) {
        row.module == read.module && row.function == read.function
      })
    })
    |> list.map(fn(row) {
      list_file.breach(
        path: list_path,
        line: row.line,
        name: row.module <> " " <> row.function,
        what: "reads no pong: take its row off the list",
      )
    })
  list.flatten([unlisted, stale, list_breaches(listed:, most_rows:)])
}

/// Every pong read of the file when it is a whole-server test module, in the order written.
fn reads_of(file: SourceFile) -> List(Read) {
  let module_name = syntax.module_name(file.path)
  let imports = syntax.imported_modules(file)
  let whole_server =
    string.starts_with(file.path, "test/")
    && !list.contains(primitive_modules, module_name)
    && list.any(whole_server_modules, list.contains(imports, _))
  case whole_server {
    False -> []
    True -> {
      let module = syntax.parse(file)
      let functions = syntax.function_starts(module)
      let starts =
        syntax.references_to(module:, from: ["game_client"], named: pong_reads)
        |> list.map(fn(reference) { syntax.location_of(reference).start })
      list.map2(
        starts,
        syntax.lines_of(text: file.text, byte_offsets: starts),
        fn(start, line) {
          Read(
            module: module_name,
            function: syntax.enclosing(functions:, offset: start),
            path: file.path,
            line:,
          )
        },
      )
    }
  }
}

/// A breach at the last row when the list holds more than `most_rows`, and one at each row
/// that is not after the row before it.
fn list_breaches(
  listed listed: List(Listed),
  most_rows most_rows: Int,
) -> List(Breach) {
  let too_many = case list.length(listed) > most_rows, list.last(listed) {
    True, Ok(last) -> [
      list_file.breach(
        path: list_path,
        line: last.line,
        name: last.module <> " " <> last.function,
        what: "is past the "
          <> int.to_string(most_rows)
          <> " rows the list may hold: move the function onto the settled read instead of listing it",
      ),
    ]
    True, Error(Nil) | False, _ -> []
  }
  let disordered =
    list_file.disordered(
      rows: listed,
      compare: fn(first: Listed, second: Listed) {
        string.compare(first.module, second.module)
        |> order.break_tie(string.compare(first.function, second.function))
      },
      path: list_path,
      line: fn(row) { row.line },
      name: fn(row) { row.module <> " " <> row.function },
      what: "is out of order or repeated: keep one row per function, sorted by module and then function",
    )
  list.append(too_many, disordered)
}
