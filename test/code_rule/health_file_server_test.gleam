//// The health-file rule over planted files and over the real health folder. Expected values
//// come from the measurements on issue 1805 (comment "Design", "Failures of the write
//// itself"): with the file server held, `read_file_info`, `filelib:ensure_path` and
//// `file:rename` blocked while a raw write did not, and `simplifile_erl.erl` makes `write`
//// the one raw call; and from this step's measurement on OTP 29.1.3, that `prim_file:rename/2`
//// returned with the server held (`look_file_test`). Each case is planted once in a made-up
//// file.

import code_rule/health_file_server
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import gleam/list
import gleam/string
import tools/owned_test
import unitest

const health = "src/genesis_prime/platform/health/planted"

pub fn no_health_module_calls_the_file_server_or_renames_a_file_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")

  let write_only =
    planted.file(health <> ".gleam", [
      "import simplifile",
      "",
      "pub fn save(path: String, text: String) -> Nil {",
      "  let assert Ok(Nil) = simplifile.write(path, text)",
      "  Nil",
      "}",
    ])
  assert planted.lines(health_file_server.breaches(write_only)) == []
    as "write is the one simplifile function a health module may call"

  let others =
    planted.file(health <> ".gleam", [
      "import simplifile",
      "",
      "pub fn look(path: String) -> Nil {",
      "  let _ = simplifile.read(path)",
      "  let _ = simplifile.write(path, \"x\")",
      "  let _ = simplifile.is_file(path)",
      "  let _ = simplifile.create_directory_all(path)",
      "  // simplifile.delete(path) is only a comment",
      "  Nil",
      "}",
    ])
  assert planted.lines(health_file_server.breaches(others)) == [4, 6, 7]
    as "each other simplifile function is a breach, a comment is not"

  let aliased =
    planted.file(health <> ".gleam", [
      "import simplifile as fs",
      "",
      "pub fn look(path: String) -> Nil {",
      "  let _ = fs.write(path, \"x\")",
      "  let _ = fs.read(path)",
      "  Nil",
      "}",
    ])
  assert planted.lines(health_file_server.breaches(aliased)) == [5]
    as "an aliased import is read through its alias"

  let unqualified =
    planted.file(health <> ".gleam", [
      "import simplifile.{create_directory, write}",
      "",
      "pub fn look(path: String) -> Nil {",
      "  let _ = write(path, \"x\")",
      "  let _ = create_directory(path)",
      "  Nil",
      "}",
    ])
  assert planted.lines(health_file_server.breaches(unqualified)) == [5]
    as "an unqualified import is read by its name"

  let renamed =
    planted.file(health <> ".gleam", [
      "import simplifile.{read as get, write as put}",
      "",
      "pub fn look(path: String) -> Nil {",
      "  let _ = put(path, \"x\")",
      "  let _ = get(path)",
      "  Nil",
      "}",
    ])
  assert planted.lines(health_file_server.breaches(renamed)) == [5]
    as "an unqualified import is read through its alias"

  let types =
    planted.file(health <> ".gleam", [
      "import simplifile.{type FileError}",
      "",
      "pub fn refused(error: FileError) -> Bool {",
      "  error == simplifile.Enoent",
      "}",
    ])
  assert planted.lines(health_file_server.breaches(types)) == []
    as "a type and a constructor of simplifile are no function"

  let external =
    planted.file(health <> ".gleam", [
      "@external(erlang, \"file\", \"rename\")",
      "fn rename(from: String, to: String) -> Nil",
      "",
      "@external(erlang, \"counters\", \"new\")",
      "fn counters(size: Int, options: List(Int)) -> Nil",
    ])
  assert list.length(health_file_server.breaches(external)) == 1
    as "an external to a file-server module is a breach, one to another module is not"

  let outside =
    planted.file("src/genesis_prime/platform/other/planted.gleam", [
      "import simplifile",
      "",
      "pub fn look(path: String) -> Nil {",
      "  let _ = simplifile.read(path)",
      "  Nil",
      "}",
    ])
  assert planted.lines(health_file_server.breaches(outside)) == []
    as "a file outside the health folder is not judged"

  let erlang =
    planted.file(health <> ".erl", [
      "-module(planted_health_ffi).",
      "-export([go/0]).",
      "",
      "go() ->",
      "    file:rename(\"a\", \"b\"),",
      "    filelib:ensure_path(\"x\"),",
      "    Fun = fun prim_file:write_file_info/2,",
      "    % file:read_file(\"x\") is only a comment",
      "    Text = \"file:read_file(1)\",",
      "    counters:add(counters:new(1, []), 1, 1),",
      "    lists:map(fun file:read_file/1, [Fun, Text]).",
    ])
  assert planted.lines(health_file_server.breaches(erlang)) == [5, 6, 7, 11]
    as "a call or fun reference of file, filelib or prim_file is a breach; a comment, a string and another module are not"

  let renames =
    planted.file(health <> ".erl", [
      "-module(planted_health_ffi).",
      "-export([go/2, twice/2, referred/0, other/1, stops/1]).",
      "",
      "go(From, To) ->",
      "    prim_file:rename(From, To).",
      "",
      "twice(From, To) -> prim_file:rename(From, To), prim_file:delete(From).",
      "",
      "referred() ->",
      "    fun prim_file:rename/2.",
      "",
      "other(From) ->",
      "    file:rename(From, \"b\"),",
      "    prim_file:rename(From, \"c\").",
    ])
  assert planted.lines(health_file_server.breaches(renames)) == [7, 13]
    as "prim_file:rename is allowed, called or referred to; another call on its line, and file:rename, are not"

  let stops =
    planted.file(health <> ".erl", [
      "-module(planted_health_ffi).",
      "go(From, To) ->",
      "    prim_file:rename(From, To),",
      "    \"never closed.",
    ])
  assert planted.lines(health_file_server.breaches(stops)) != []
    as "text that does not scan is a breach, whatever it calls"

  let renamed_in_gleam =
    planted.file(health <> ".gleam", [
      "@external(erlang, \"prim_file\", \"rename\")",
      "fn rename(from: String, to: String) -> Nil",
      "",
      "@external(erlang, \"prim_file\", \"delete\")",
      "fn delete(path: String) -> Nil",
    ])
  assert list.length(health_file_server.breaches(renamed_in_gleam)) == 2
    as "a Gleam external to prim_file is a breach, rename too: its result is no Gleam value"

  // The real folder holds Gleam and Erlang files, so the rule cannot pass by finding nothing.
  let gleam_files =
    repository.sources(under: ["src"])
    |> list.filter(fn(file) {
      string.starts_with(file.path, health_file_server.folder)
    })
  let erlang_files =
    repository.erlang_sources(under: ["src"])
    |> list.filter(fn(file) {
      string.starts_with(file.path, health_file_server.folder)
    })
  assert gleam_files != [] && erlang_files != []
    as "the health folder holds Gleam and Erlang source"
  rule_report.check_breaches(
    rule: "health_file_server",
    breaches: list.flat_map(
      list.append(gleam_files, erlang_files),
      health_file_server.breaches,
    ),
  )
}
