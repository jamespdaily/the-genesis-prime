//// The whole-server rule. A test is whole-server when it, or a function it
//// reaches in a test module, refers to a function that starts the server's
//// listener or application. The count is exact against `ceiling`: a new
//// whole-server test raises it in its pull request, a cut lowers it. Every case
//// is planted (made-up files, no process, no database) except the last three,
//// which read the repository's files (`src`, `test` and `dev`).

import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type SourceFile, Breach, SourceFile}
import code_rule/whole_server_rule
import gleam/int
import gleam/list
import gleam/string
import tools/owned_test
import unitest

/// A planted test module `test/<name>.gleam` from its lines.
fn module(name: String, lines: List(String)) -> SourceFile {
  planted.file("test/" <> name <> ".gleam", lines)
}

/// The name and line of each whole-server test found.
fn found(files: List(SourceFile)) -> List(#(String, Int)) {
  whole_server_rule.whole_server_tests(files:)
  |> list.map(fn(entry) { #(entry.name, entry.line) })
}

/// A module `support` whose public `start_it` starts the server.
fn starting_support() -> SourceFile {
  module("support", [
    "import genesis_prime/root/server",
    "",
    "pub fn start_it() {",
    "  server.start()",
    "}",
    "",
    "pub fn with_server(next) {",
    "  start_it()",
    "  next()",
    "}",
  ])
}

pub fn a_function_that_refers_to_a_starter_is_whole_server_whichever_starter_it_is_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #("genesis_prime/root/server", "server", "start"),
      #("genesis_prime/root/application", "application", "start"),
      #("genesis_prime/root/application", "application", "start_server"),
      #(
        "genesis_prime/root/application",
        "application",
        "start_server_unless_stopping",
      ),
      #("genesis_prime/platform/socket/listener", "listener", "supervised"),
      #("root/serving_node", "serving_node", "start"),
      #("root/serving_node", "serving_node", "start_node"),
    ],
    fn(row) {
      let #(module_path, qualifier, function) = row
      let file =
        module("a_test", [
          "import " <> module_path,
          "",
          "pub fn a_test() {",
          "  " <> qualifier <> "." <> function <> "()",
          "}",
        ])
      assert found([file]) == [#("a_test", 3)]
        as { qualifier <> "." <> function }
    },
  )
}

pub fn a_test_that_reaches_a_starter_through_helpers_and_support_modules_is_whole_server_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let deep =
    module("sub/deep_support", [
      "import support",
      "",
      "pub fn level_one() {",
      "  level_two()",
      "}",
      "",
      "fn level_two() {",
      "  level_three()",
      "}",
      "",
      "fn level_three() {",
      "  support.start_it()",
      "}",
    ])
  list.each(
    [
      #("a helper of the same module", [
        "pub fn a_test() {",
        "  helper()",
        "}",
        "",
        "fn helper() {",
        "  support.start_it()",
        "}",
      ]),
      #("a support module", ["pub fn a_test() {", "  support.start_it()", "}"]),
      #("a support module in a subfolder, three links deep", [
        "pub fn a_test() {",
        "  deep_support.level_one()",
        "}",
      ]),
      #("a function used through `use`", [
        "pub fn a_test() {",
        "  use <- support.with_server",
        "  Nil",
        "}",
      ]),
      #("a function passed as a value", [
        "pub fn a_test() {",
        "  list.map([1], helper)",
        "}",
        "",
        "fn helper(_) {",
        "  support.start_it()",
        "}",
      ]),
    ],
    fn(row) {
      let #(reason, body) = row
      let imports = [
        "import gleam/list",
        "import sub/deep_support",
        "import support",
        "",
      ]
      let file = module("a_test", list.append(imports, body))
      assert found([starting_support(), deep, file]) == [#("a_test", 5)]
        as reason
    },
  )
  let runner =
    planted.file("src/genesis_prime/runner.gleam", [
      "import genesis_prime/root/server",
      "",
      "pub fn run() {",
      "  server.start()",
      "}",
      "",
      "pub fn run_test() {",
      "  run()",
      "}",
    ])
  let dev_client =
    planted.file("dev/tools/dev_client.gleam", [
      "import genesis_prime/runner",
      "",
      "pub fn play() {",
      "  runner.run()",
      "}",
    ])
  let through =
    module("through_test", [
      "import tools/dev_client",
      "import genesis_prime/runner",
      "",
      "pub fn through_src_test() {",
      "  runner.run()",
      "}",
      "",
      "pub fn through_dev_test() {",
      "  dev_client.play()",
      "}",
    ])
  assert found([runner, dev_client, through])
    == [#("through_src_test", 4), #("through_dev_test", 8)]
    as "a function of src or dev that starts the server makes its test whole-server; a `_test` function of src is not counted"
}

pub fn a_starter_named_through_an_alias_or_an_unqualified_import_is_found_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let replay =
    module("tools/wire_replay_support", [
      "import genesis_prime/root/server",
      "",
      "pub fn run() {",
      "  server.start()",
      "}",
    ])
  list.each(
    [
      #("an aliased support module", [
        "import tools/wire_replay_support as support",
        "",
        "pub fn a_test() {",
        "  support.run()",
        "}",
      ]),
      #("an unqualified import", [
        "import genesis_prime/root/server.{start}",
        "",
        "pub fn a_test() {",
        "  start()",
        "}",
      ]),
      #("an unqualified import under an alias", [
        "import genesis_prime/root/server.{start as begin}",
        "",
        "pub fn a_test() {",
        "  begin()",
        "}",
      ]),
      #("the starter's module aliased", [
        "import genesis_prime/root/server as s",
        "",
        "pub fn a_test() {",
        "  s.start()",
        "}",
      ]),
    ],
    fn(row) {
      let #(reason, lines) = row
      assert found([replay, module("a_test", lines)]) == [#("a_test", 3)]
        as reason
    },
  )
}

pub fn a_name_that_is_not_a_starter_is_not_whole_server_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let other = module("other", ["pub fn start() {", "  Nil", "}"])
  list.each(
    [
      #("another function of the module", [
        "import genesis_prime/root/server",
        "",
        "pub fn a_test() {",
        "  server.port()",
        "}",
      ]),
      #("another function of application", [
        "import genesis_prime/root/application",
        "",
        "pub fn a_test() {",
        "  application.ending()",
        "}",
      ]),
      #("a type of the module", [
        "import genesis_prime/root/server",
        "",
        "pub fn a_test() {",
        "  let _settings: server.Settings = todo",
        "}",
      ]),
      #("another module's start", [
        "import other",
        "",
        "pub fn a_test() {",
        "  other.start()",
        "}",
      ]),
      #("a local variable named like the module", [
        "import genesis_prime/root/server",
        "",
        "pub fn a_test() {",
        "  let server = Nil",
        "  server.start",
        "}",
      ]),
      #("a comment", [
        "import genesis_prime/root/server",
        "",
        "pub fn a_test() {",
        "  // server.start()",
        "  Nil",
        "}",
      ]),
      #("a string", [
        "import genesis_prime/root/server",
        "",
        "pub fn a_test() {",
        "  \"server.start()\"",
        "}",
      ]),
      #("a local binding named like an unqualified import", [
        "import genesis_prime/root/server.{start}",
        "",
        "pub fn a_test() {",
        "  let start = fn() { Nil }",
        "  start()",
        "}",
      ]),
      #("a local binding named like a function of the module", [
        "import genesis_prime/root/server",
        "",
        "pub fn a_test() {",
        "  let helper = fn() { Nil }",
        "  helper()",
        "}",
        "",
        "fn helper() {",
        "  server.start()",
        "}",
      ]),
    ],
    fn(row) {
      let #(reason, lines) = row
      assert found([other, module("a_test", lines)]) == [] as reason
    },
  )
}

pub fn only_a_public_function_ending_in_test_is_counted_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    module("a_test", [
      "import genesis_prime/root/server",
      "",
      "fn private_test() {",
      "  server.start()",
      "}",
      "",
      "pub fn helper() {",
      "  server.start()",
      "}",
      "",
      "pub fn pure_test() {",
      "  Nil",
      "}",
      "",
      "pub fn whole_test() {",
      "  helper()",
      "  private_test()",
      "}",
    ])
  assert found([file]) == [#("whole_test", 15)]
}

pub fn support_functions_that_call_each_other_in_a_cycle_end_the_search_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    module("a_test", [
      "import genesis_prime/platform/socket/listener",
      "",
      "fn ping() {",
      "  pong()",
      "}",
      "",
      "fn pong() {",
      "  ping()",
      "  listener.supervised()",
      "}",
      "",
      "fn left() {",
      "  right()",
      "}",
      "",
      "fn right() {",
      "  left()",
      "}",
      "",
      "pub fn through_the_cycle_test() {",
      "  ping()",
      "}",
      "",
      "pub fn in_a_cycle_with_none_test() {",
      "  left()",
      "}",
    ])
  assert found([file]) == [#("through_the_cycle_test", 20)]
}

/// A test file with `count` whole-server tests and one pure test.
fn tests_file(count: Int) -> SourceFile {
  module(
    "a_test",
    list.flatten([
      ["import genesis_prime/root/server", ""],
      list.index_map(list.repeat(Nil, count), fn(_, index) {
        "pub fn t" <> int.to_string(index) <> "_test() { server.start() }"
      }),
      ["pub fn pure_test() { Nil }"],
    ]),
  )
}

pub fn a_count_equal_to_the_ceiling_is_clean_and_one_above_or_below_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #(2, 2, True, "equal"),
      #(2, 3, False, "one above"),
      #(2, 1, False, "one below"),
      #(0, 0, True, "none, ceiling 0"),
      #(0, 1, False, "one, ceiling 0"),
    ],
    fn(row) {
      let #(ceiling, count, clean, reason) = row
      let breaches =
        whole_server_rule.breaches(files: [tests_file(count)], ceiling:)
      assert { breaches == [] } == clean as reason
    },
  )
}

pub fn the_breach_says_whether_to_raise_or_lower_the_ceiling_and_names_the_count_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  assert whole_server_rule.breaches(files: [tests_file(3)], ceiling: 2)
    == [
      Breach(
        path: "test/code_rule/whole_server_rule.gleam",
        line: 1,
        rule: "3 whole-server tests, the ceiling is 2: a new one raises the ceiling in its pull request, with the reason",
      ),
    ]
  assert whole_server_rule.breaches(files: [tests_file(1)], ceiling: 2)
    == [
      Breach(
        path: "test/code_rule/whole_server_rule.gleam",
        line: 1,
        rule: "1 whole-server tests, the ceiling is 2: a cut lowers the ceiling to the count",
      ),
    ]
}

pub fn each_starter_is_a_public_function_of_its_module_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let holding =
    list.map(whole_server_rule.starters, fn(starter) {
      let directory = case
        string.starts_with(starter.module, "genesis_prime/")
      {
        True -> "src/"
        False -> "test/"
      }
      planted.file(directory <> starter.module <> ".gleam", [
        "pub fn " <> starter.function <> "() { Nil }",
      ])
    })
  assert whole_server_rule.missing_starters(files: holding) == []
    as "every starter planted as a public function is found"
  let private =
    list.map(holding, fn(file) {
      SourceFile(..file, text: string.replace(file.text, "pub fn ", "fn "))
    })
  assert list.length(whole_server_rule.missing_starters(files: private))
    == list.length(whole_server_rule.starters)
    as "a private function is refused, one breach per starter"
  assert list.length(whole_server_rule.missing_starters(files: []))
    == list.length(whole_server_rule.starters)
    as "a module that is not there is refused"
  rule_report.check_breaches(
    rule: "whole_server",
    breaches: whole_server_rule.missing_starters(files: list.append(
      repository.sources(["src"]),
      repository.sources(["test"]),
    )),
  )
}

pub fn a_new_whole_server_test_planted_beside_the_repositorys_files_breaks_the_ceiling_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  let files = repository.sources(["src", "test", "dev"])
  let count = list.length(whole_server_rule.whole_server_tests(files:))
  let new_test =
    module("planted_new_test", [
      "import tools/wire_replay_support",
      "",
      "pub fn a_new_one_test() {",
      "  wire_replay_support.run()",
      "}",
    ])
  let beside = list.append(files, [new_test])
  assert whole_server_rule.breaches(files: beside, ceiling: count)
    == [
      Breach(
        path: "test/code_rule/whole_server_rule.gleam",
        line: 1,
        rule: int.to_string(count + 1)
          <> " whole-server tests, the ceiling is "
          <> int.to_string(count)
          <> ": a new one raises the ceiling in its pull request, with the reason",
      ),
    ]
    as "a test that reaches the replay's server through the support is one more"
}

pub fn the_whole_server_tests_of_the_repository_equal_the_ceiling_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "whole_server",
    breaches: whole_server_rule.breaches(
      files: repository.sources(["src", "test", "dev"]),
      ceiling: whole_server_rule.ceiling,
    ),
  )
}

/// A planted test module whose one whole-server test follows the `before` lines.
fn marked_module(before: List(String)) -> SourceFile {
  module(
    "a_test",
    list.flatten([
      ["import genesis_prime/root/server", ""],
      before,
      ["pub fn a_test() {", "  server.start()", "}"],
    ]),
  )
}

pub fn a_test_that_reaches_a_listener_with_no_marker_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let no_marker =
    "a whole-server test has no `// Whole server: <reason>` line directly above it"
  assert whole_server_rule.marker_breaches(files: [marked_module([])])
    == [Breach(path: "test/a_test.gleam", line: 3, rule: no_marker)]
    as "no line above the test"
  assert whole_server_rule.marker_breaches(files: [
      marked_module(["// Whole server: a reason", "", "// another comment"]),
    ])
    == [Breach(path: "test/a_test.gleam", line: 6, rule: no_marker)]
    as "a marker that is not directly above the test is none"
  assert whole_server_rule.marker_breaches(files: [
      marked_module(["// Whole server: a reason"]),
    ])
    == []
    as "a marker directly above is clean"
  assert whole_server_rule.marker_breaches(files: [
      marked_module(["/// A doc line.", "// Whole server: a reason"]),
    ])
    == []
    as "a marker between the doc lines and the function is clean"
}

pub fn a_marked_test_that_reaches_no_listener_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    module("a_test", [
      "// Whole server: it was once a whole-server test",
      "pub fn pure_test() {",
      "  Nil",
      "}",
      "",
      "// Whole server: and this one",
      "fn helper() {",
      "  Nil",
      "}",
    ])
  let no_listener =
    "this `// Whole server:` marker is above a function that reaches no listener or application"
  assert whole_server_rule.marker_breaches(files: [file])
    == [
      Breach(path: "test/a_test.gleam", line: 1, rule: no_listener),
      Breach(path: "test/a_test.gleam", line: 6, rule: no_listener),
    ]
}

pub fn a_marker_with_no_reason_text_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let no_reason = "the `// Whole server:` marker gives no reason"
  list.each(
    ["// Whole server:", "// Whole server:   ", "//   Whole server:"],
    fn(marker) {
      assert whole_server_rule.marker_breaches(files: [marked_module([marker])])
        == [Breach(path: "test/a_test.gleam", line: 3, rule: no_reason)]
        as marker
    },
  )
}

pub fn every_whole_server_test_of_the_repository_carries_its_marker_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "whole_server",
    breaches: whole_server_rule.marker_breaches(
      files: repository.sources([
        "src",
        "test",
        "dev",
      ]),
    ),
  )
}
