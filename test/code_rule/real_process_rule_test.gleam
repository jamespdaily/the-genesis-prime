//// The real-process rule. A test that reaches a function which starts a node, a
//// script or a build is tagged `real_process` (its own part, two at a time) or
//// `client_rows` (a part that runs alone). Every case is planted (made-up files,
//// no process) except the last two, which read the repository's files.

import code_rule/planted
import code_rule/real_process_rule.{ShortCall}
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type SourceFile, Breach}
import gleam/list
import gleam/string
import tools/owned_test
import unitest

/// The line of each test the rule refuses in the files, with the rule's own list
/// of short calls.
fn refused(files: List(SourceFile)) -> List(Int) {
  planted.lines(real_process_rule.untagged_breaches(
    files:,
    short_calls: real_process_rule.short_calls,
  ))
}

/// The names of the tests that reach a starter.
fn found(files: List(SourceFile)) -> List(String) {
  real_process_rule.real_process_tests(
    files:,
    short_calls: real_process_rule.short_calls,
  )
  |> list.map(fn(entry) { entry.name })
}

/// The planted node helpers: the two starts of `serving_node` and the fresh
/// node's, each declared as the real module declares it.
fn node_helpers() -> List(SourceFile) {
  [
    planted.test_module("root/serving_node", [
      "@external(erlang, \"serving_node_ffi\", \"start\")",
      "pub fn start_node(module: String, environment: List(a)) -> Nil",
      "",
      "pub fn real_settings(pool: a) -> a {",
      "  pool",
      "}",
    ]),
    planted.test_module("support/fresh_node", [
      "@external(erlang, \"fresh_node_ffi\", \"run\")",
      "pub fn run(module module: String, function function: String) -> Nil",
      "",
      "pub fn must_return(module module: String, function function: String) {",
      "  run(module:, function:)",
      "}",
    ]),
  ]
}

/// The planted database helper: every program it runs goes through `run_command`, and the
/// migration script's runs are its `migrate` and `migrate_over`.
fn database_helper() -> SourceFile {
  planted.test_module("support/database_support", [
    "@external(erlang, \"database_support_ffi\", \"run_command\")",
    "pub fn run_command(program: String) -> Nil",
    "",
    "pub fn psql() {",
    "  run_command(\"psql\")",
    "}",
    "",
    "pub fn migrate(database: String) {",
    "  run_command(\"apply_migrations.sh\")",
    "}",
    "",
    "pub fn migrate_over(database: String) {",
    "  run_command(\"apply_migrations.sh\")",
    "}",
    "",
    "pub fn shared() {",
    "  create_shared()",
    "}",
    "",
    "fn create_shared() {",
    "  build_shared()",
    "}",
    "",
    "pub fn build_shared() {",
    "  migrate(\"template\")",
    "}",
  ])
}

/// A test of one line in `body`, after the tag lines, in `test/a_test.gleam`,
/// with the functions `helpers` below it.
fn a_test(
  imports: List(String),
  tags: List(String),
  body: String,
  helpers: List(String),
) -> SourceFile {
  planted.test_module(
    "a_test",
    list.flatten([
      imports,
      ["", "pub fn a_test() {"],
      tags,
      [body, "}", ""],
      helpers,
    ]),
  )
}

fn tagged_with(tag: String) -> List(String) {
  ["  use <- unitest.tag(\"" <> tag <> "\")"]
}

pub fn an_untagged_test_that_reaches_a_node_start_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let support =
    planted.test_module("starting_support", [
      "import root/serving_node",
      "",
      "pub fn boot() {",
      "  serving_node.start_node(\"a\", [])",
      "}",
    ])
  let direct = "  serving_node.start_node(\"a\", [])"
  let node = ["import root/serving_node"]
  list.each(
    [
      #("the test calls serving_node.start_node", node, [], direct, [], True),
      #(
        "it calls a function of its own file that does",
        node,
        [],
        "  helper()",
        ["fn helper() {", "  serving_node.start_node(\"a\", [])", "}"],
        True,
      ),
      #(
        "it calls a support module's function that does",
        ["import starting_support"],
        [],
        "  starting_support.boot()",
        [],
        True,
      ),
      #(
        "it calls fresh_node.must_return",
        ["import support/fresh_node"],
        [],
        "  fresh_node.must_return(module: \"a\", function: \"b\")",
        [],
        True,
      ),
      #(
        "the same test tagged real_process",
        node,
        tagged_with("real_process"),
        direct,
        [],
        False,
      ),
      #(
        "with another tag only",
        node,
        tagged_with("code_rule"),
        direct,
        [],
        True,
      ),
      #(
        "tagged client_rows, whose part runs alone",
        node,
        tagged_with("client_rows"),
        direct,
        [],
        False,
      ),
      #(
        "with real_process among several tags",
        node,
        ["  use <- unitest.tags([\"registry\", \"real_process\"])"],
        direct,
        [],
        False,
      ),
      #(
        "with real_process and the tag of another part, which would run it twice",
        node,
        ["  use <- unitest.tags([\"serial\", \"real_process\"])"],
        direct,
        [],
        True,
      ),
    ],
    fn(row) {
      let #(reason, imports, tags, body, helpers, is_refused) = row
      let files = [
        support,
        a_test(imports, tags, body, helpers),
        ..node_helpers()
      ]
      assert found(files) == ["a_test"] as reason
      let expected = case is_refused {
        True -> [list.length(imports) + 2]
        False -> []
      }
      assert refused(files) == expected as reason
    },
  )
}

pub fn an_untagged_test_that_reaches_a_script_run_or_a_scratch_build_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let support = [
    planted.test_module("scripts/workflow/play_service/play_service_support", [
      "import shellout",
      "",
      "pub fn run_script(path: String) {",
      "  shellout.command(run: path, with: [], in: \".\", opt: [])",
      "}",
    ]),
    planted.test_module("scripts/workflow/soak/soak_support", [
      "import scripts/workflow/play_service/play_service_support as support",
      "",
      "pub fn run() {",
      "  support.run_script(\"launcher\")",
      "}",
    ]),
    planted.test_module("support/scratch_project", [
      "import shellout",
      "",
      "pub fn gleam(project: String) {",
      "  shellout.command(run: \"gleam\", with: [], in: project, opt: [])",
      "}",
    ]),
    database_helper(),
  ]
  list.each(
    [
      #(
        "shellout.command in the test itself",
        "import shellout",
        "  shellout.command(run: \"a\", with: [], in: \".\", opt: [])",
      ),
      #(
        "play_service_support.run_script",
        "import scripts/workflow/play_service/play_service_support",
        "  play_service_support.run_script(\"a\")",
      ),
      #(
        "soak_support's run",
        "import scripts/workflow/soak/soak_support",
        "  soak_support.run()",
      ),
      #(
        "a scratch_project build",
        "import support/scratch_project",
        "  scratch_project.gleam(\"a\")",
      ),
      #(
        "apply_migrations.sh through database_support.migrate",
        "import support/database_support",
        "  database_support.migrate(\"a\")",
      ),
      #(
        "apply_migrations.sh through database_support.migrate_over",
        "import support/database_support",
        "  database_support.migrate_over(\"a\")",
      ),
      #(
        "a template build of the test's own through database_support.build_shared",
        "import support/database_support",
        "  database_support.build_shared()",
      ),
    ],
    fn(row) {
      let #(reason, import_, body) = row
      let untagged = [a_test([import_], [], body, []), ..support]
      assert refused(untagged) == [3] as reason
      let tagged = [
        a_test([import_], tagged_with("real_process"), body, []),
        ..support
      ]
      assert found(tagged) == ["a_test"] as reason
      assert refused(tagged) == [] as { reason <> ", tagged" }
    },
  )
}

pub fn a_short_call_the_rule_lists_starts_no_real_process_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let helpers = [
    database_helper(),
    planted.test_module("code_rule/repository", [
      "@external(erlang, \"repository_ffi\", \"tracked_files\")",
      "fn tracked_files() -> String",
      "",
      "pub fn tracked_paths() {",
      "  tracked_files()",
      "}",
    ]),
    planted.test_module("support/slot_pipe", [
      "@external(erlang, \"slot_pipe_ffi\", \"swap\")",
      "fn swap_file(file: String) -> Nil",
      "",
      "pub fn swap(file: String) {",
      "  swap_file(file)",
      "}",
    ]),
    planted.file("dev/tools/table_generator.gleam", [
      "import shellout",
      "",
      "pub fn generate() {",
      "  format_in()",
      "}",
      "",
      "fn format_in() {",
      "  shellout.command(run: \"gleam\", with: [\"format\"], in: \".\", opt: [])",
      "}",
    ]),
    planted.test_module("code_rule/rule_report", [
      "import shellout",
      "",
      "pub fn check() {",
      "  fire()",
      "}",
      "",
      "fn fire() {",
      "  shellout.command(run: \"rule_fire.sh\", with: [], in: \".\", opt: [])",
      "}",
    ]),
  ]
  list.each(
    [
      #("psql through database_support", "support/database_support", "psql()"),
      #(
        "the run's one template build, whichever test asks first",
        "support/database_support",
        "shared()",
      ),
      #(
        "git ls-files through repository",
        "code_rule/repository",
        "tracked_paths()",
      ),
      #("mkfifo through slot_pipe", "support/slot_pipe", "swap(\"a\")"),
      #(
        "gleam format through the table generator",
        "tools/table_generator",
        "generate()",
      ),
      #(
        "rule_fire.sh through a rule's report",
        "code_rule/rule_report",
        "check()",
      ),
    ],
    fn(row) {
      let #(reason, imported, call) = row
      let assert Ok(qualifier) = list.last(string.split(imported, "/"))
      let file =
        a_test(
          ["import " <> imported],
          [],
          "  " <> qualifier <> "." <> call,
          [],
        )
      assert found([file, ..helpers]) == [] as reason
    },
  )
  // The same test reaches a starter when the function that runs the program is
  // not the listed one, so the list, not the graph, is what lets it through.
  let unlisted =
    planted.test_module("code_rule/unlisted", [
      "import shellout",
      "",
      "pub fn format() {",
      "  shellout.command(run: \"gleam\", with: [\"format\"], in: \".\", opt: [])",
      "}",
    ])
  let file =
    a_test(["import code_rule/unlisted"], [], "  unlisted.format()", [])
  assert found([file, unlisted, ..helpers]) == ["a_test"]
    as "a function the rule does not list is a start"
  let reached =
    a_test(["import support/slot_pipe"], [], "  slot_pipe.swap(\"a\")", [])
  let listed = ShortCall("support/slot_pipe", "swap_file", "mkfifo")
  let gone = ShortCall("support/slot_pipe", "gone", "a call that was removed")
  assert real_process_rule.stale_breaches(
      files: [reached, ..helpers],
      short_calls: [listed],
    )
    == []
    as "an entry a test reaches is no breach"
  let assert [Breach(rule:, ..)] =
    real_process_rule.stale_breaches(files: [reached, ..helpers], short_calls: [
      listed,
      gone,
    ])
    as "a listed entry that no test reaches is a breach"
  assert string.contains(rule, "support/slot_pipe.gone")
    as "the breach names the entry"
}

pub fn a_test_that_only_reads_a_node_helpers_settings_starts_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let import_ = ["import root/serving_node"]
  let settings = a_test(import_, [], "  serving_node.real_settings(1)", [])
  assert found([settings, ..node_helpers()]) == []
    as "importing a node helper starts nothing: the rule follows calls"
  let start = a_test(import_, [], "  serving_node.start_node(\"a\", [])", [])
  assert found([start, ..node_helpers()]) == ["a_test"]
    as "the same import with a start is found"
}

pub fn every_process_primitive_of_test_src_and_dev_is_counted_or_listed_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  let binding =
    planted.file("test/support/planted_start.gleam", [
      "@external(erlang, \"planted_start_ffi\", \"run\")",
      "pub fn run() -> Nil",
    ])
  let erlang =
    planted.file("test/support/planted_start_ffi.erl", [
      "-module(planted_start_ffi).",
      "-export([run/0]).",
      "run() -> helper().",
      "helper() -> os:cmd(\"sleep 1\").",
    ])
  let unbound =
    planted.file("test/support/planted_unbound_ffi.erl", [
      "-module(planted_unbound_ffi).",
      "go() -> open_port({spawn, \"sleep 1\"}, []).",
    ])
  let imported =
    planted.file("test/support/planted_import.gleam", [
      "import shellout",
      "",
      "pub fn width() {",
      "  shellout.which(\"a\")",
      "}",
    ])
  let breaches = fn(files, sources) {
    real_process_rule.primitive_breaches(
      files:,
      erlang: sources,
      short_calls: [],
      tool_calls: [],
    )
    |> list.map(fn(breach) { breach.path })
  }
  assert breaches([binding], [erlang]) == ["test/support/planted_start.gleam"]
    as "a binding of an Erlang function that reaches os:cmd is neither counted nor listed"
  assert breaches([], [unbound]) == ["test/support/planted_unbound_ffi.erl"]
    as "a primitive no Gleam function binds is a breach"
  assert breaches([imported], []) == ["test/support/planted_import.gleam"]
    as "a shellout import with no start the rule sees is a breach"
  assert real_process_rule.primitive_breaches(
      files: [binding],
      erlang: [erlang],
      short_calls: [ShortCall("support/planted_start", "run", "planted")],
      tool_calls: [],
    )
    == []
    as "the listed binding is accounted for"
  rule_report.check_breaches(
    rule: "real_process",
    breaches: real_process_rule.primitive_breaches(
      files: repository.sources(["src", "test", "dev"]),
      erlang: repository.erlang_sources(["src", "test", "dev"]),
      short_calls: real_process_rule.short_calls,
      tool_calls: real_process_rule.tool_calls,
    ),
  )
}

pub fn no_test_of_the_repository_starts_a_real_process_untagged_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  let files = repository.sources(["src", "test", "dev"])
  let short_calls = real_process_rule.short_calls
  assert real_process_rule.real_process_tests(files:, short_calls:) != []
    as "the rule finds the tests that start a real process, so it is not reading nothing"
  rule_report.check_breaches(
    rule: "real_process",
    breaches: list.append(
      real_process_rule.untagged_breaches(files:, short_calls:),
      real_process_rule.stale_breaches(files:, short_calls:),
    ),
  )
}
