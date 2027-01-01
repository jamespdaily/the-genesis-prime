//// The real-time rule. Expected values are the rule of the writing-tests
//// skill: a test never depends on the real clock (a process on the operating
//// system's timers, a sleep, a wait bounded by a real time) and never runs under
//// a production time limit shorter than its own deadline, 30 s
//// (`owned_test.run`'s). A breach is a source of real time named in a test file,
//// or a literal deadline below 30 s in a setting a process runs by, reported at
//// its line; a file on the exception list is no breach, and a listed file with
//// none left is one. Every case is planted in a made-up file.

import code_rule/planted
import code_rule/real_time_rule.{Exception, Listed}
import code_rule/repository
import code_rule/rule_report
import code_rule/source
import code_rule/syntax
import glance
import gleam/int
import gleam/list
import gleam/string
import tools/owned_test
import unitest

/// The planted test file: the imports, then the body's lines inside one
/// function, so each case states only what differs. The first body line is
/// line 15.
fn planted_lines(body: List(String)) -> List(String) {
  list.flatten([
    [
      "import genesis_prime/platform/socket/script",
      "import tools/dashboard/subscribers",
      "import genesis_prime/connection/state as connection_state",
      "import genesis_prime/platform/login/auth_connection",
      "import genesis_prime/platform/login/sts_connection",
      "import genesis_prime/platform/readiness",
      "import genesis_prime/root/server",
      "import genesis_prime/platform/service/shell as service_shell",
      "import genesis_prime/map/registry as world_map_registry",
      "import gleam/erlang/process",
      "import other",
      "import bots/socket_read",
      "",
      "pub fn planted() {",
    ],
    body,
    ["}"],
  ])
}

fn real_clock() -> real_time_rule.Rule {
  real_time_rule.RealClock(exceptions: [])
}

/// A case of the real-clock row over one planted file.
fn clock_case(
  lines: List(String),
  expected: List(Int),
  reason: String,
) -> Case {
  Case(
    rule: real_clock(),
    files: [planted.file("test/planted_test.gleam", lines)],
    expected: Lines(expected),
    reason:,
  )
}

/// Each row: the body's lines (the first is line 15), the breach lines, and why.
fn clock_rows(rows: List(#(List(String), List(Int), String))) -> List(Case) {
  list.map(rows, fn(row) {
    let #(body, lines, reason) = row
    clock_case(planted_lines(body), lines, reason)
  })
}

/// Each row: the whole file's lines, the breach lines, and why.
fn clock_files(rows: List(#(List(String), List(Int), String))) -> List(Case) {
  list.map(rows, fn(row) {
    let #(lines, expected, reason) = row
    clock_case(lines, expected, reason)
  })
}

/// Each row: the body's lines (the first is line 7), the breach lines, and why.
fn support_rows(rows: List(#(List(String), List(Int), String))) -> List(Case) {
  list.map(rows, fn(row) {
    let #(body, lines, reason) = row
    clock_case(support_caller(body), lines, reason)
  })
}

/// Each row: an Erlang file's lines, the breach lines, and why.
fn erlang_rows(rows: List(#(List(String), List(Int), String))) -> List(Case) {
  list.map(rows, fn(row) {
    let #(lines, expected, reason) = row
    Case(
      rule: real_clock(),
      files: [planted.file("test/planted_ffi.erl", lines)],
      expected: Lines(expected),
      reason:,
    )
  })
}

fn a_reference_to_the_operating_system_script_in_a_test_file_is_a_breach_cases() -> List(
  Case,
) {
  let rows =
    clock_rows([
      #(["  let scripts = script.operating_system"], [15], "the script"),
      #(
        [
          "  script.operating_system_timer(subject:, timer:, reference:, after_ms:)",
        ],
        [15],
        "the script's timer",
      ),
      #(["  service_shell.real_time()"], [15], "the service shells' real time"),
      #(
        ["  process.send_after(subject, 100, Nil)"],
        [15],
        "a timer on the operating system's scheduler",
      ),
      #(
        ["  let arm = subscribers.send_after"],
        [15],
        "the dashboard's real arm",
      ),
      #(["  socket_read.Within(100)"], [15], "a read bounded by a real time"),
      #(
        [
          "  let scripts = script.operating_system",
          "  service_shell.real_time()",
        ],
        [15, 16],
        "each reference, at its own line",
      ),
      #(
        [
          "  list.map(rows, fn(row) {",
          "    server.Served(..row, scripts: script.operating_system)",
          "  })",
        ],
        [16],
        "a reference inside a closure",
      ),
      #(
        ["  assert other.operating_system() == Nil"],
        [],
        "a function of the same name in another module",
      ),
      #(
        ["  script.issued(seed: 1)"],
        [],
        "another function of the script's module",
      ),
      #(
        ["  assert operating_system() == Nil"],
        [],
        "a function of the file's own",
      ),
      #(
        ["  other.send_after(subject, 100)"],
        [],
        "send_after of a module that is not the operating system's",
      ),
    ])
  // Each row: the whole planted file's lines, the breach lines, and why.
  let files = [
    #(
      [
        "import genesis_prime/platform/socket/script as os_script",
        "",
        "pub fn planted() {",
        "  os_script.operating_system",
        "}",
      ],
      [4],
      "the module imported under an alias",
    ),
    #(
      [
        "import genesis_prime/platform/socket/script.{operating_system}",
        "",
        "pub fn planted() {",
        "  operating_system",
        "}",
      ],
      [4],
      "the function imported unqualified",
    ),
    #(
      [
        "import genesis_prime/platform/socket/script.{operating_system as os}",
        "",
        "pub fn planted() {",
        "  os",
        "}",
      ],
      [4],
      "the function imported unqualified under an alias",
    ),
    #(
      ["import support/fresh_node", "", "pub fn planted() {", "  Nil", "}"],
      [1],
      "a separate node of the test's, at its import",
    ),
    #(
      ["import root/serving_node", "", "pub fn planted() {", "  Nil", "}"],
      [1],
      "a serving node",
    ),
    #(
      ["import root/real_start_node", "", "pub fn planted() {", "  Nil", "}"],
      [1],
      "a real start node",
    ),
  ]
  list.append(rows, clock_files(files))
}

fn process_sleep_is_a_breach_and_sleep_forever_is_not_cases() -> List(Case) {
  let rows =
    clock_rows([
      #(["  process.sleep(1)"], [15], "a sleep of 1 ms"),
      #(["  process.sleep(wait_ms)"], [15], "a sleep of a variable time"),
      #(
        ["  process.spawn_unlinked(process.sleep_forever)"],
        [],
        "a process that sleeps for ever has no time to depend on",
      ),
      #(["  process.sleep_forever()"], [], "sleep_forever called"),
    ])
  let imported = [
    "import gleam/erlang/process.{sleep}",
    "",
    "pub fn planted() {",
    "  sleep(1)",
    "}",
  ]
  list.append(rows, [
    clock_case(imported, [4], "sleep imported unqualified"),
  ])
}

fn a_receive_bounded_above_0_is_a_breach_and_one_bounded_at_0_is_not_cases() -> List(
  Case,
) {
  clock_rows([
    #(["  process.receive(subject, 100)"], [15], "receive, positional"),
    #(
      ["  process.receive(from: subject, within: 5000)"],
      [15],
      "receive, labelled",
    ),
    #(
      ["  process.selector_receive(selector, within: wait_ms)"],
      [15],
      "selector_receive of a variable time, which may not be 0",
    ),
    #(
      ["  selector |> process.selector_receive(within: 1000)"],
      [15],
      "selector_receive in a pipe",
    ),
    #(
      ["  list.map(subjects, process.receive(_, 10))"],
      [15],
      "receive as a function capture",
    ),
    #(
      ["  list.map(subjects, process.receive)"],
      [15],
      "receive passed as a function: its bound is not stated",
    ),
    #(["  process.receive(subject, within: 0)"], [], "receive at 0"),
    #(["  process.receive(subject, 0)"], [], "receive at 0, positional"),
    #(
      ["  process.selector_receive(from: selector, within: 0)"],
      [],
      "selector_receive at 0",
    ),
    #(
      ["  selector |> process.selector_receive(within: 0)"],
      [],
      "selector_receive at 0 in a pipe",
    ),
    #(["  process.receive_forever(subject)"], [], "receive_forever"),
    #(
      ["  process.selector_receive_forever(selector)"],
      [],
      "selector_receive_forever",
    ),
    #(["  other.receive(subject, 100)"], [], "receive of another module"),
  ])
}

fn a_helper_in_a_support_module_cases() -> List(Case) {
  // A support module holds no test, so the rule reads every file under `test/`.
  let file =
    planted.file("test/planted_support.gleam", [
      "import genesis_prime/platform/socket/script",
      "",
      "pub fn scripts() {",
      "  script.operating_system",
      "}",
    ])
  [
    Case(
      rule: real_clock(),
      files: [file],
      expected: Placed([
        #("test/planted_support.gleam", 4, "script.operating_system"),
      ]),
      reason: "a helper in a support module that names real time",
    ),
  ]
}

/// A planted test file that imports the support modules, then the body inside
/// one function. The first body line is line 7.
fn support_caller(body: List(String)) -> List(String) {
  list.flatten([
    [
      "import root/ask_support",
      "import support/content_support",
      "import support/login_support",
      "import support/world_support",
      "",
      "pub fn planted() {",
    ],
    body,
    ["}"],
  ])
}

fn a_call_of_a_support_function_that_runs_the_real_clock_is_a_breach_cases() -> List(
  Case,
) {
  // Each row: the body's lines (the first is line 7), the breach lines, and why.
  let rows = [
    #(
      ["  let settings = login_support.servers_settings()"],
      [7],
      "the server's own settings",
    ),
    #(
      ["  login_support.servers_settings_over(spawns:)"],
      [7],
      "the server's own settings over a content load",
    ),
    #(
      [
        "  login_support.servers_settings()",
        "  login_support.servers_settings_over(spawns:)",
      ],
      [7, 8],
      "each call, at its own line",
    ),
    #(["  login_support.stop(started)"], [], "the stop of a tree"),
    #(
      ["  login_support.on_the_clock(settings:, time:)"],
      [],
      "the driven clock's own setting",
    ),
    #(["  login_support.start(time:)"], [], "the tree on the driven clock"),
    #(
      ["  login_support.settings(pool:, time:)"],
      [],
      "the settings of a tree on the driven clock",
    ),
    #(
      ["  login_support.servers_settings_on(time:)"],
      [],
      "the server's own settings on the driven clock",
    ),
    #(
      ["  ask_support.gate(name:, shutdown_ms: 1000, time:)"],
      [],
      "a gate on the driven clock",
    ),
    #(
      ["  ask_support.start_on(time:, rule:, directory:, with:)"],
      [],
      "a listener on the driven clock",
    ),
    #(
      [
        "  world_support.start(time:, spawns:, respawn_ms: 1, idle_stop_ms: 1, sweep_ms: 1)",
      ],
      [],
      "a world on the driven clock",
    ),
    #(
      ["  ask_support.start_tree(child)"],
      [],
      "a tree whose child decides its clock",
    ),
    #(
      ["  content_support.load(database:)"],
      [],
      "a load whose attempts end by no time of their own",
    ),
    #(
      ["  content_support.load_asking(database:, ask:, probe:)"],
      [],
      "a load whose wait the caller gives",
    ),
    #(["  world_support.stop(world:)"], [], "the stop of a world"),
    #(["  other.start()"], [], "start of another module"),
  ]
  let support = support_rows(rows)
  // Each row: the whole file's lines, the breach lines, and why.
  let files = [
    #(
      [
        "import support/login_support as logins",
        "",
        "pub fn planted() {",
        "  logins.servers_settings()",
        "}",
      ],
      [4],
      "the support module imported under an alias",
    ),
    #(
      [
        "import support/login_support.{servers_settings}",
        "",
        "pub fn planted() {",
        "  servers_settings()",
        "}",
      ],
      [4],
      "the function imported unqualified",
    ),
  ]
  list.append(support, clock_files(files))
}

fn a_new_test_through_login_support_cases() -> List(Case) {
  let planted_test =
    planted.file("test/planted_via_support_test.gleam", [
      "import support/login_support",
      "import tools/owned_test",
      "",
      "pub fn a_new_test() {",
      "  use <- owned_test.run(5000)",
      "  login_support.servers_settings()",
      "}",
    ])
  [
    Case(
      rule: real_clock(),
      files: [planted_test],
      expected: Placed([
        #(
          "test/planted_via_support_test.gleam",
          6,
          "login_support.servers_settings",
        ),
      ]),
      reason: "a new test that reaches real time through login_support is a breach, being on no list",
    ),
  ]
}

pub fn each_entry_point_is_a_public_function_of_its_support_module_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let sources = repository.sources(["test"])
  assert real_time_rule.entry_points() != []
    as "the rule names its entry points"
  list.each(real_time_rule.entry_points(), fn(entry) {
    let path = "test/" <> entry.module <> ".gleam"
    let assert Ok(file) = list.find(sources, fn(file) { file.path == path })
      as { path <> " is a support module under test/" }
    let module = syntax.parse(file)
    assert list.any(module.functions, fn(definition) {
      definition.definition.name == entry.function
      && definition.definition.publicity == glance.Public
    })
      as { entry.module <> "." <> entry.function <> " is a public function" }
    assert entry.because != "" as "each entry says what makes it real time"
  })
}

fn entry_point_cases() -> List(Case) {
  list.map(real_time_rule.entry_points(), fn(entry) {
    clock_case(
      [
        "import " <> entry.module,
        "",
        "pub fn planted() {",
        "  " <> entry.module <> "." <> entry.function <> "()",
        "}",
      ],
      [4],
      entry.module <> "." <> entry.function <> " called is a breach",
    )
  })
}

fn a_send_after_in_a_test_erlang_file_is_a_breach_cases() -> List(Case) {
  // Each row: the file's lines, the breach lines, and why.
  let rows = [
    #(["f() ->", "    erlang:send_after(10, self(), tick)."], [2], "send_after"),
    #(
      ["f() ->", "    erlang:start_timer(10, self(), tick)."],
      [2],
      "start_timer",
    ),
    #(["f() ->", "    timer:sleep(20)."], [2], "timer:sleep"),
    #(["f() ->", "    timer:send_after(20, tick)."], [2], "timer:send_after"),
    #(
      ["f() ->", "    receive tick -> ok after 100 -> late end."],
      [2],
      "a receive that gives up after 100 ms",
    ),
    #(
      [
        "f(T) ->",
        "    receive",
        "        tick -> ok",
        "    after T -> late",
        "    end.",
      ],
      [4],
      "a receive that gives up after a variable time",
    ),
    #(
      [
        "f() ->",
        "    try",
        "        receive tick -> ok after 5 -> late end",
        "    after",
        "        cleanup()",
        "    end.",
      ],
      [3],
      "a receive inside a try with an after",
    ),
    #(
      ["f() ->", "    timer:apply_after(20, m, f, [])."],
      [2],
      "timer:apply_after",
    ),
    #(
      ["f() ->", "    timer:apply_interval(20, m, f, [])."],
      [2],
      "timer:apply_interval",
    ),
    #(
      ["f() ->", "    timer:send_interval(20, tick)."],
      [2],
      "timer:send_interval",
    ),
    #(
      ["f() ->", "    receive tick -> ok after 0 -> none end."],
      [],
      "a receive that looks and gives up at once",
    ),
    #(
      ["f() ->", "    receive tick -> ok after infinity -> never end."],
      [],
      "a receive that waits for ever has no time bound",
    ),
    #(
      [
        "f() ->",
        "    receive",
        "        tick ->",
        "            maybe",
        "                ok ?= work()",
        "            else",
        "                _ -> failed",
        "            end",
        "    after 5 -> late",
        "    end.",
      ],
      [9],
      "a maybe block in a receive's clause, which has its own end",
    ),
    #(
      ["f() ->", "    receive tick -> ok end."],
      [],
      "a receive with no time bound",
    ),
    #(
      ["f() ->", "    try work()", "    after", "        cleanup()", "    end."],
      [],
      "an after of a try is no timeout",
    ),
    #(
      [
        "f() ->",
        "    Fun = fun() -> ok end,",
        "    try Fun()",
        "    after",
        "        cleanup()",
        "    end.",
      ],
      [],
      "a try after a fun that has its own end",
    ),
    #(
      [
        "%% erlang:send_after(10, self(), tick) and timer:sleep(20)",
        "f() ->",
        "    \"timer:sleep(20)\".",
      ],
      [],
      "a comment and a string",
    ),
    #(
      ["f() ->", "    other:send_after(10, self(), tick)."],
      [],
      "send_after of another module",
    ),
  ]
  erlang_rows(rows)
}

fn a_send_deadline_below_the_tests_deadline_in_server_settings_is_a_breach_cases() -> List(
  Case,
) {
  clock_rows([
    #(
      ["  server.Settings(send_deadline_ms: 300, other: 1)"],
      [15],
      "the send deadline of the server's settings",
    ),
    #(
      ["  server.Settings(..settings, send_deadline_ms: 300)"],
      [15],
      "the send deadline in a record update",
    ),
    #(
      ["  server.World(maps_call_ms: 1000, other: 1)"],
      [15],
      "the Maps call of the world",
    ),
    #(
      ["  server.World(..world, maps_call_ms: 2000)"],
      [15],
      "the Maps call in a record update",
    ),
    #(
      ["  readiness.Settings(within_ms: 250, attempt_ms: 100, pause_ms: 20)"],
      [15, 15],
      "both deadlines of the readiness settings, a line for each",
    ),
    #(
      ["  readiness.Settings(within_ms: 30_000, attempt_ms: 20, pause_ms: 100)"],
      [15],
      "one short deadline of two",
    ),
    #(
      ["  world_map_registry.find_or_start(maps:, map:, deadline_ms: 100)"],
      [15],
      "the deadline of a find or start",
    ),
    #(
      [
        "  server.Served(settings: sts_connection.Settings(ask_deadline_ms: 5000))",
      ],
      [15],
      "the ask deadline of the sts connection, in a listener",
    ),
    #(
      [
        "  server.Served(settings: auth_connection.Settings(ask_deadline_ms: 5000))",
      ],
      [15],
      "the ask deadline of the auth connection, in a listener",
    ),
    #(
      [
        "  server.Served(settings: connection_state.Settings(ask_deadline_ms: 5000))",
      ],
      [15],
      "the ask deadline of the game connection, in a listener",
    ),
    #(
      [
        "  let settings = connection_state.Settings(ask_deadline_ms: 5000)",
        "  server.Served(settings:)",
      ],
      [15],
      "the settings built apart from the listener that takes them",
    ),
    #(
      [
        "  server.Served(",
        "    ..row,",
        "    settings: connection_state.Settings(..row.settings, ask_deadline_ms: 1000),",
        "  )",
      ],
      [17],
      "the ask deadline cut in an update of the listener",
    ),
    #(
      ["  connection_state.Settings(ask_deadline_ms: 4000, rate:)"],
      [],
      "the ask deadline of a pure rule test, which is data",
    ),
    #(
      ["  server.Settings(send_deadline_ms: 29_999)"],
      [15],
      "just under the test's deadline",
    ),
    #(
      ["  server.Settings(send_deadline_ms: 30_000)"],
      [],
      "the test's deadline itself",
    ),
    #(
      ["  server.Settings(send_deadline_ms: 86_400_000)"],
      [],
      "a deadline far beyond the test's",
    ),
    #(
      ["  server.Settings(send_deadline_ms: deadline_ms)"],
      [],
      "a deadline held in a variable",
    ),
    #(
      ["  server.Settings(send_deadline_ms:)"],
      [],
      "a deadline given by its label",
    ),
    #(
      ["  server.World(idle_stop_ms: 300, sweep_ms: 100, respawn_ms: 50)"],
      [],
      "a millisecond field that is rule data, not a deadline",
    ),
    #(
      ["  other.Settings(send_deadline_ms: 300)"],
      [],
      "the field of another module's settings",
    ),
    #(
      ["  world_map_registry.find(maps:, map:, deadline_ms: 100)"],
      [],
      "another function of the registry",
    ),
  ])
}

fn a_listed_file_cases() -> List(Case) {
  let sleeping =
    planted.file("test/sleeping_test.gleam", [
      "import gleam/erlang/process",
      "",
      "pub fn planted() {",
      "  process.sleep(1)",
      "}",
    ])
  let clean =
    planted.file("test/clean_test.gleam", ["pub fn planted() {", "  Nil", "}"])
  let ticking =
    planted.file("test/ticking_ffi.erl", ["f() ->", "    timer:sleep(20)."])
  let listed = fn(path) { Exception(path:, reason: "a planted reason") }
  // Each row: the listed files, the Gleam and the Erlang files, the (path, line,
  // text of the rule) of each breach in the order reported, and why.
  let rows = [
    #(
      [],
      [sleeping, clean],
      [ticking],
      [
        #("test/sleeping_test.gleam", 4, "process.sleep"),
        #("test/ticking_ffi.erl", 2, "timer:sleep"),
      ],
      "a file that names real time and is not listed",
    ),
    #(
      [listed("test/sleeping_test.gleam"), listed("test/ticking_ffi.erl")],
      [sleeping, clean],
      [ticking],
      [],
      "listed files are no breach",
    ),
    #(
      [
        listed("test/sleeping_test.gleam"),
        listed("test/clean_test.gleam"),
        listed("test/ticking_ffi.erl"),
      ],
      [sleeping, clean],
      [ticking],
      [#("test/clean_test.gleam", 1, "holds no source of real time")],
      "a listed file with none left",
    ),
    #(
      [listed("test/gone_test.gleam")],
      [clean],
      [],
      [#("test/gone_test.gleam", 1, "is not a file under test/")],
      "a listed file that does not exist",
    ),
    #(
      [listed("test/sleeping_test.gleam")],
      [sleeping, clean],
      [ticking],
      [#("test/ticking_ffi.erl", 2, "timer:sleep")],
      "a listing covers its own file only",
    ),
  ]
  list.map(rows, fn(row) {
    let #(listed_files, files, erlang_files, expected, reason) = row
    Case(
      rule: real_time_rule.RealClock(exceptions: listed_files),
      files: list.append(files, erlang_files),
      expected: Placed(expected),
      reason:,
    )
  })
}

// ── The rows of the real-time rule ──────────────────────────────────────────

/// What a row is expected to report: the lines, or each breach's path, line and a part of
/// its text.
type Expected {
  Lines(List(Int))
  Placed(List(#(String, Int, String)))
}

/// One planted case: the rule's row, the files read, what it reports and why.
type Case {
  Case(
    rule: real_time_rule.Rule,
    files: List(source.SourceFile),
    expected: Expected,
    reason: String,
  )
}

/// The planted test file of the probe cases: the imports, then the body's lines inside one
/// function, so each case states only what differs. The first body line is line 7.
fn probe_lines(body: List(String)) -> List(String) {
  list.flatten([
    [
      "import support/event_wait",
      "import bots/login_client",
      "import support/mailbox_support",
      "import other",
      "",
      "pub fn planted() {",
    ],
    body,
    ["}"],
  ])
}

fn probe_case(
  lines: List(String),
  expected: List(Int),
  reason: String,
) -> Case {
  Case(
    real_time_rule.EventualProbe,
    [planted.file("test/planted_test.gleam", lines)],
    Lines(expected),
    reason,
  )
}

fn probe_body_case(
  body: List(String),
  expected: List(Int),
  reason: String,
) -> Case {
  probe_case(probe_lines(body), expected, reason)
}

/// A planted test module `test/planted_test.gleam` whose one function `a_test` runs `body`
/// (its first line is line 5), after the imports given.
fn module_reading(
  imports imports: List(String),
  body body: List(String),
) -> source.SourceFile {
  planted.file(
    "test/planted_test.gleam",
    list.flatten([imports, [""], ["pub fn a_test() {"], body, ["}"]]),
  )
}

const read = "  game_client.read_until_pong(game:, have:, number: 1)"

fn pong_case(
  file: source.SourceFile,
  listed: List(real_time_rule.Listed),
  most_rows: Int,
  expected: List(Int),
  reason: String,
) -> Case {
  Case(
    real_time_rule.PongBarrier(listed:, most_rows:),
    [file],
    Lines(expected),
    reason,
  )
}

fn body_case(lines: List(String), expected: List(Int), reason: String) -> Case {
  Case(
    real_time_rule.TestBody,
    [planted.file("test/planted_test.gleam", lines)],
    Lines(expected),
    reason,
  )
}

fn a_probe_breach_cases() -> List(Case) {
  [
    Case(
      rule: real_time_rule.EventualProbe,
      files: [
        planted.file(
          "test/planted_test.gleam",
          probe_lines(["  assert mailbox_support.queued(pid) == 0"]),
        ),
      ],
      expected: Placed([#("test/planted_test.gleam", 7, "event_wait.until")]),
      reason: "a probe breach names the file and the rule",
    ),
  ]
}

// ── The receive bound ───────────────────────────────────────────────────────

fn receive_bound() -> real_time_rule.Rule {
  real_time_rule.ReceiveBound(exceptions: real_time_rule.receive_exceptions())
}

/// A case of the receive-bound row over planted files.
fn bound_case(
  files: List(source.SourceFile),
  expected: List(Int),
  reason: String,
) -> Case {
  Case(rule: receive_bound(), files:, expected: Lines(expected), reason:)
}

const bound_imports = [
  "import gleam/erlang/process", "import gleam/list", "import other",
]

/// The planted file `path`: the imports, a blank line, then `pub fn planted() {`
/// and the body. `at` are the body's lines, counted from 0, that the rule
/// is expected to refuse.
fn bound_in(
  path path: String,
  imports imports: List(String),
  body body: List(String),
  at at: List(Int),
  reason reason: String,
) -> Case {
  let first = list.length(imports) + 3
  bound_case(
    [
      planted.file(
        path,
        list.flatten([imports, ["", "pub fn planted() {"], body, ["}"]]),
      ),
    ],
    list.map(at, fn(index) { first + index }),
    reason,
  )
}

fn bound_row(body: List(String), at: List(Int), reason: String) -> Case {
  bound_in(
    path: "test/planted_test.gleam",
    imports: bound_imports,
    body:,
    at:,
    reason:,
  )
}

/// A planted file of exactly these lines, refused at `expected`.
fn bound_lines(
  path path: String,
  lines lines: List(String),
  expected expected: List(Int),
  reason reason: String,
) -> Case {
  bound_case([planted.file(path, lines)], expected, reason)
}

fn erlang_bound(
  lines: List(String),
  expected: List(Int),
  reason: String,
) -> Case {
  bound_lines(path: "test/planted_ffi.erl", lines:, expected:, reason:)
}

fn receive_bound_cases() -> List(Case) {
  let helper_row = fn(body, at, reason) {
    bound_in(
      path: "test/planted_test.gleam",
      imports: ["import support/already_there", "import gleam/list"],
      body:,
      at:,
      reason:,
    )
  }
  [
    bound_row(["  process.receive(subject, 0)"], [0], "a receive at 0"),
    bound_row(
      ["  process.receive(from: subject, within: 0)"],
      [0],
      "a labelled receive at 0",
    ),
    bound_row(
      ["  process.selector_receive(from: selector, within: 0)"],
      [0],
      "a selector_receive at 0",
    ),
    bound_row(["  subject |> process.receive(0)"], [0], "a piped receive at 0"),
    bound_row(
      ["  list.map(subjects, process.receive(_, 0))"],
      [0],
      "a captured receive at 0",
    ),
    bound_in(
      path: "test/planted_test.gleam",
      imports: ["import gleam/erlang/process.{receive}"],
      body: ["  receive(subject, 0)"],
      at: [0],
      reason: "an unqualified import of receive, called at 0",
    ),
    bound_in(
      path: "test/planted_test.gleam",
      imports: ["import gleam/erlang/process as p"],
      body: ["  p.receive(subject, 0)"],
      at: [0],
      reason: "an aliased import of process, receive at 0",
    ),
    bound_in(
      path: "test/support/planted_support.gleam",
      imports: bound_imports,
      body: ["  process.receive(subject, 0)"],
      at: [0],
      reason: "a zero bound in a support module",
    ),
    bound_in(
      path: "test/planted_test.gleam",
      imports: ["import gleam/erlang/process", "import support/event_wait"],
      body: [
        "  event_wait.until(\"x\", fn() {",
        "    process.receive(subject, 0) == Ok(1)",
        "  })",
      ],
      at: [1],
      reason: "a zero bound inside the closure of an event_wait.until",
    ),
    bound_in(
      path: "test/platform/readiness_test.gleam",
      imports: bound_imports,
      body: ["  process.receive(subject, 0)"],
      at: [0],
      reason: "a zero bound in a file the real-clock row exempts: this row ignores that list",
    ),
    bound_in(
      path: "test/support/already_there.gleam",
      imports: bound_imports,
      body: ["  process.receive(subject, 0)"],
      at: [],
      reason: "the one module that looks at a mailbox without waiting",
    ),
    bound_in(
      path: "test/platform/readiness_test.gleam",
      imports: bound_imports,
      body: ["  process.receive(subject, within: wait_ms)"],
      at: [0],
      reason: "a variable bound, in a file the real-clock row exempts: it may be 0",
    ),
    bound_in(
      path: "test/planted_test.gleam",
      imports: bound_imports,
      body: ["  process.receive(subject, within: other.wait_ms)"],
      at: [0],
      reason: "a constant of another module as the bound",
    ),
    bound_lines(
      path: "test/planted_test.gleam",
      lines: [
        "import gleam/erlang/process",
        "",
        "const wait_ms = 100",
        "",
        "pub fn planted() {",
        "  process.receive(subject, within: wait_ms)",
        "}",
      ],
      expected: [],
      reason: "a constant of the same module with a positive literal",
    ),
    bound_lines(
      path: "test/planted_test.gleam",
      lines: [
        "import gleam/erlang/process",
        "",
        "const wait_ms = 0",
        "",
        "pub fn planted() {",
        "  process.receive(subject, within: wait_ms)",
        "}",
      ],
      expected: [6],
      reason: "a constant of the same module whose value is 0",
    ),
    bound_row(
      ["  let receive = process.receive", "  receive(subject, 0)"],
      [0],
      "the function as a value: its bound is not read",
    ),
    bound_row(
      ["  list.map(subjects, process.receive)"],
      [0],
      "the function passed on: its bound is not read",
    ),
    bound_row(
      [
        "  process.receive(subject, 10)",
        "  process.receive_forever(subject)",
        "  other.receive(subject, 0)",
      ],
      [],
      "a positive literal, a wait with no bound and another module's receive are no breach of this row",
    ),
    bound_lines(
      path: "test/tools/owned_test.gleam",
      lines: [
        "import gleam/erlang/process",
        "",
        "fn wait(within) {",
        "  process.selector_receive(selector, within:)",
        "}",
        "",
        "fn other(within) {",
        "  process.selector_receive(selector, within:)",
        "}",
      ],
      expected: [8],
      reason: "the runner's own wait takes the time left of the test's deadline; the same call in another function is refused",
    ),
    bound_lines(
      path: "test/planted_test.gleam",
      lines: [
        "import gleam/erlang/process.{receive}",
        "",
        "pub fn planted(receive) {",
        "  receive(subject, 0)",
        "}",
      ],
      expected: [4],
      reason: "a parameter named receive is read as the import: no scope is resolved, and a refusal is the safe side",
    ),
    helper_row(
      ["  already_there.look(subject, because: \"the call returned\")"],
      [],
      "a look with a literal reason",
    ),
    helper_row(
      ["  already_there.look(subject, \"the call returned\")"],
      [],
      "a look with the reason by position",
    ),
    helper_row(
      [
        "  list.map(subjects, already_there.look(_, because: \"the call returned\"))",
      ],
      [],
      "a capture with the subject as the hole and a literal reason",
    ),
    helper_row(
      ["  list.map(reasons, already_there.look(subject, _))"],
      [0],
      "a capture whose hole is the reason",
    ),
    helper_row(
      ["  already_there.look(subject, because: reason)"],
      [0],
      "a reason held in a variable",
    ),
    helper_row(
      ["  already_there.look(subject, because:)"],
      [0],
      "a punned label as the reason",
    ),
    helper_row(
      [
        "  already_there.look(subject, because: \"\")",
        "  already_there.look(subject, because: \"  \")",
      ],
      [0, 1],
      "a blank reason and a reason of spaces",
    ),
    helper_row(
      [
        "  let look = already_there.look",
        "  list.map(subjects, already_there.look)",
      ],
      [0, 1],
      "the helper as a value: its reason is not read",
    ),
    bound_in(
      path: "test/planted_test.gleam",
      imports: ["import support/already_there as there"],
      body: [
        "  there.look(subject, reason)",
        "  there.look(subject, \"the call returned\")",
      ],
      at: [0],
      reason: "an aliased import of the helper: a variable reason is refused, a literal is not",
    ),
    bound_in(
      path: "test/planted_test.gleam",
      imports: ["import support/already_there.{look}"],
      body: [
        "  look(subject, reason)",
        "  look(subject, \"the call returned\")",
      ],
      at: [0],
      reason: "an unqualified import of the helper: a variable reason is refused, a literal is not",
    ),
    bound_lines(
      path: "test/support/already_there.gleam",
      lines: [
        "import gleam/erlang/process",
        "",
        "pub fn look(from subject, because reason) {",
        "  process.receive(subject, 0)",
        "}",
        "",
        "pub fn message(from subject, because reason) {",
        "  look(subject, reason)",
        "}",
      ],
      expected: [],
      reason: "the helper's own functions pass their reason on",
    ),
    erlang_bound(
      ["f() ->", "    receive tick -> ok after 0 -> none end."],
      [2],
      "a receive that only looks",
    ),
    erlang_bound(
      [
        "f() ->",
        "    receive tick -> ok after infinity -> none end,",
        "    receive tick -> ok after 100 -> none end.",
      ],
      [],
      "a receive that waits for ever or a time is another row's",
    ),
    erlang_bound(
      [
        "f() ->",
        "    %% receive tick -> ok after 0 -> none end",
        "    X = \"receive tick -> ok after 0 -> none end\",",
        "    X.",
      ],
      [],
      "an after 0 in a comment or a string is no receive",
    ),
    erlang_bound(
      ["f() ->", "    try g()", "    after", "        0", "    end."],
      [],
      "the after of a try is no receive's",
    ),
    erlang_bound(
      [
        "f() ->",
        "    receive",
        "        a ->",
        "            receive b -> ok after 0 -> none end",
        "    after infinity -> ok",
        "    end.",
      ],
      [4],
      "a receive inside a receive's clause is found at its own line, the outer one is not",
    ),
    bound_lines(
      path: "test/support/spawn_watch_ffi.erl",
      lines: [
        "drain(S) ->",
        "    receive",
        "        x -> drain(S)",
        "    after 0 -> S",
        "    end.",
      ],
      expected: [],
      reason: "the tracer's drain runs after trace_delivered(all)",
    ),
    bound_lines(
      path: "test/support/spawn_watch_ffi.erl",
      lines: [
        "drain(S) ->",
        "    receive x -> ok after 0 -> S end.",
        "",
        "other() ->",
        "    receive x -> ok after 0 -> none end.",
      ],
      expected: [5],
      reason: "another function of that file is refused",
    ),
    bound_lines(
      path: "test/support/spawn_watch_ffi.erl",
      lines: [
        "drain(S) ->",
        "    receive x -> ok after 0 -> S end,",
        "    receive y -> ok after 0 -> S end.",
      ],
      expected: [3],
      reason: "a second look in the drain itself is refused: the exception is one look",
    ),
  ]
}

/// Every case of the table: the real-clock scan's, then the other rows'.
fn time_cases() -> List(Case) {
  list.flatten([
    a_reference_to_the_operating_system_script_in_a_test_file_is_a_breach_cases(),
    process_sleep_is_a_breach_and_sleep_forever_is_not_cases(),
    a_receive_bounded_above_0_is_a_breach_and_one_bounded_at_0_is_not_cases(),
    a_helper_in_a_support_module_cases(),
    a_call_of_a_support_function_that_runs_the_real_clock_is_a_breach_cases(),
    a_new_test_through_login_support_cases(),
    entry_point_cases(),
    a_send_after_in_a_test_erlang_file_is_a_breach_cases(),
    a_send_deadline_below_the_tests_deadline_in_server_settings_is_a_breach_cases(),
    a_listed_file_cases(),
    a_probe_breach_cases(),
    receive_bound_cases(),
    row_cases(),
  ])
}

fn row_cases() -> List(Case) {
  let whole_server = ["import bots/game_client", "import support/login_support"]
  let reading =
    module_reading(
      imports: ["import bots/game_client", "import support/login_support"],
      body: [read],
    )
  let both =
    planted.file("test/planted_test.gleam", [
      "import bots/game_client",
      "import support/login_support",
      "",
      "pub fn a_test() {",
      read,
      "}",
      "",
      "pub fn b_test() {",
      read,
      "}",
    ])
  let silent =
    module_reading(
      imports: ["import bots/game_client", "import support/login_support"],
      body: ["  Nil"],
    )
  let row = fn(function, line) {
    Listed(module: "planted_test", function:, line:)
  }
  [
    probe_body_case(
      [
        "  event_wait.until(\"the monitor\", fn() {",
        "    mailbox_support.monitored(pid) == []",
        "  })",
      ],
      [],
      "a probe in the closure of the wait",
    ),
    probe_body_case(
      [
        "  event_wait.until(\"the queue\", fn() {",
        "    list.any(pids, fn(pid) { mailbox_support.queued(pid) == 0 })",
        "  })",
      ],
      [],
      "a probe in a closure inside the wait's closure",
    ),
    probe_body_case(
      [
        "  event_wait.until(\"the port\", fn() { login_client.refused(port) })",
      ],
      [],
      "the refused-port probe in the closure of the wait",
    ),
    probe_case(
      [
        "import support/event_wait as waiting",
        "import support/mailbox_support as mailbox",
        "",
        "pub fn planted() {",
        "  waiting.until(\"x\", fn() { mailbox.queued(pid) == 0 })",
        "}",
      ],
      [],
      "both modules imported under an alias",
    ),
    probe_case(
      [
        "import support/event_wait.{until}",
        "import support/mailbox_support.{queued}",
        "",
        "pub fn planted() {",
        "  until(\"x\", fn() { queued(pid) == 0 })",
        "}",
      ],
      [],
      "both functions imported unqualified",
    ),
    probe_case(
      [
        "import gleam/erlang/process",
        "import support/mailbox_support",
        "",
        "pub fn planted() {",
        "  assert mailbox_support.queued(process.self()) == 0",
        "}",
      ],
      [],
      "a probe of the test's own mailbox",
    ),
    probe_case(
      [
        "import gleam/erlang/process as p",
        "import support/mailbox_support as mailbox",
        "",
        "pub fn planted() {",
        "  assert mailbox.tagged(pid: p.self(), tag: tag) == 0",
        "}",
      ],
      [],
      "a probe of the test's own mailbox, both modules under an alias",
    ),
    probe_case(
      [
        "import support/mailbox_support",
        "",
        "pub fn planted() {",
        "  assert mailbox_support.monitored(mailbox_support.settled(pid)) == []",
        "}",
      ],
      [],
      "a probe of a process that has taken what it was sent",
    ),
    probe_case(
      [
        "import support/mailbox_support.{settled}",
        "",
        "pub fn planted() {",
        "  assert mailbox_support.queued(pid: settled(pid)) == 0",
        "}",
      ],
      [],
      "a settled process given by label, `settled` imported unqualified",
    ),
    probe_body_case(
      ["  assert mailbox_support.monitored(pid) == []"],
      [7],
      "monitored",
    ),
    probe_body_case(
      ["  assert mailbox_support.queued(pid) == 0"],
      [7],
      "queued",
    ),
    probe_body_case(
      ["  assert mailbox_support.tagged(pid, tag) == 0"],
      [7],
      "tagged",
    ),
    probe_body_case(
      ["  assert mailbox_support.tagged_by_reference(pid) == 0"],
      [7],
      "tagged_by_reference",
    ),
    probe_body_case(
      ["  assert mailbox_support.call_waiting_from(pid:, caller:)"],
      [7],
      "call_waiting_from",
    ),
    probe_body_case(["  assert login_client.refused(port)"], [7], "refused"),
    probe_body_case(
      [
        "  list.each(pids, fn(pid) {",
        "    assert mailbox_support.monitored(pid) == []",
        "  })",
      ],
      [8],
      "a closure given to another function",
    ),
    probe_body_case(
      [
        "  event_wait.until(\"x\", fn() { True })",
        "  assert mailbox_support.tagged(pid, tag) == 0",
      ],
      [8],
      "a probe after the wait has ended",
    ),
    probe_body_case(
      [
        "  let taken = mailbox_support.settled(pid)",
        "  assert mailbox_support.queued(taken) == 0",
      ],
      [8],
      "a settled pid held in a variable is not the settled form: the process may have been sent more since",
    ),
    probe_body_case(
      [
        "  let waiting = mailbox_support.call_waiting_from(pid:, caller:)",
        "  mailbox_support.queued(pid) + mailbox_support.queued(caller)",
      ],
      [7, 8, 8],
      "every probe, a line once for each",
    ),
    probe_case(
      [
        "import bots/login_client",
        "",
        "fn gone(port) {",
        "  login_client.refused(port)",
        "}",
      ],
      [4],
      "a probe in a helper is a breach since the caller waits for the helper, not the probe",
    ),
    probe_body_case(
      ["  assert other.queued(pid) == 0"],
      [],
      "a module that is not the probe's",
    ),
    probe_body_case(
      ["  assert queued(pid) == 0"],
      [],
      "a function of the file's own",
    ),
    probe_body_case(
      ["  assert mailbox_support.drain(subject) == []"],
      [],
      "a function of the probe's module that is no probe",
    ),
    body_case(
      [
        "import tools/owned_test", "", "pub fn short_test() {",
        "  use <- owned_test.run(5000)", "  assert 1 == 1", "}", "",
        "pub fn long_test() {", "  use <- owned_test.run(60_000)",
        "  assert 1 == 1", "}",
      ],
      [],
      "a test that starts inside the helper is not a breach",
    ),
    body_case(
      [
        "import tools/owned_test", "", "pub fn bare_test() {", "  assert 1 == 1",
        "}", "", "pub fn late_test() {", "  let value = 1",
        "  use <- owned_test.run(5000)", "  assert value == 1", "}", "",
        "pub fn other_helper_test() {", "  use <- other.run(5000)",
        "  assert 1 == 1", "}", "", "pub fn conforming_test() {",
        "  use <- owned_test.run(5000)", "  assert 1 == 1", "}",
      ],
      [3, 7, 13],
      "a public test that does not start inside the helper is a breach at its line",
    ),
    body_case(
      [
        "fn private_test() {", "  assert 1 == 1", "}", "", "pub fn helper() {",
        "  assert 1 == 1", "}", "", "pub fn test_prefix() {", "  assert 1 == 1",
        "}", "", "pub fn main() {", "  Nil", "}",
      ],
      [],
      "a private function and a public function that is not a test are ignored",
    ),
    pong_case(
      module_reading(imports: whole_server, body: [read]),
      [],
      1,
      [5],
      "the qualified `game_client.read_until_pong` is a breach at its line",
    ),
    pong_case(
      module_reading(imports: whole_server, body: [
        "  game_client.read_through_pong(game:, have:, number: 1)",
      ]),
      [],
      1,
      [5],
      "`read_through_pong` is a breach as well",
    ),
    pong_case(
      module_reading(
        imports: [
          "import bots/game_client.{read_until_pong}",
          "import support/login_support",
        ],
        body: ["  read_until_pong(game:, have:, number: 1)"],
      ),
      [],
      1,
      [5],
      "the unqualified imported form is a breach",
    ),
    pong_case(
      module_reading(
        imports: ["import bots/game_client", "import support/game_wire_support"],
        body: [read],
      ),
      [],
      1,
      [5],
      "a module that imports `game_wire_support` is a whole-server module too",
    ),
    pong_case(
      module_reading(imports: ["import bots/game_client"], body: [read]),
      [],
      1,
      [4],
      "a module that imports neither `login_support` nor `game_wire_support` is read too",
    ),
    pong_case(
      planted.file("test/x_support.gleam", [
        "import bots/game_client",
        "",
        "pub fn read_after(game game, have have) {",
        read,
        "}",
      ]),
      [],
      1,
      [4],
      "a support module's helper that reads a pong is a breach as well",
    ),
    pong_case(
      planted.file("test/support/game_wire_support.gleam", [
        "import bots/game_client",
        "",
        "pub fn read_settled() {",
        read,
        "}",
        "",
        "pub fn press_and_fire() {",
        read,
        "}",
      ]),
      [],
      1,
      [8],
      "`game_wire_support`'s `read_settled` is made of pongs, but its other functions are not exempt",
    ),
    pong_case(
      planted.file("test/root/game_wire_settled_test.gleam", [
        "import bots/game_client",
        "import support/login_support",
        "",
        "pub fn a_test() {",
        read,
        "}",
      ]),
      [],
      1,
      [],
      "the primitive's own tests read a pong, to show what it misses",
    ),
    pong_case(
      module_reading(imports: whole_server, body: [read]),
      [row("a_test", 1)],
      1,
      [],
      "a function on the list may read a pong",
    ),
    pong_case(
      module_reading(imports: whole_server, body: [
        "  game_client.read_until(game:, have:, found: fn(_) { True })",
      ]),
      [],
      1,
      [],
      "a read to a named frame is no pong read",
    ),
    pong_case(
      both,
      [row("a_test", 1), row("b_test", 2)],
      1,
      [2],
      "a second row past the most of 1 is a breach at that row",
    ),
    pong_case(
      both,
      [row("a_test", 1), row("b_test", 2)],
      3,
      [2],
      "fewer rows than the most is a breach at the last row, so a gone row is no slack",
    ),
    pong_case(
      reading,
      [row("a_test", 1), row("a_test", 2)],
      2,
      [2],
      "a repeated row is a breach at the repeat",
    ),
    pong_case(
      both,
      [row("b_test", 1), row("a_test", 2)],
      2,
      [2],
      "a row out of order is a breach at it",
    ),
    pong_case(
      silent,
      [row("a_test", 1)],
      1,
      [1],
      "a row for a function that reads no pong is a stale row, a breach at its line",
    ),
    pong_case(
      reading,
      [Listed(module: "gone_test", function: "a_test", line: 1)],
      1,
      [1, 5],
      "a row for a module that is gone is stale, and the read it never covered is a breach",
    ),
  ]
}

pub fn a_merged_rule_refuses_every_breach_its_old_rules_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  list.each(time_cases(), fn(row) {
    let found = real_time_rule.breaches(rule: row.rule, files: row.files)
    case row.expected {
      Lines(lines) -> {
        assert list.sort(planted.lines(found), int.compare) == lines
          as row.reason
        let paths = list.map(row.files, fn(file) { file.path })
        assert list.all(found, fn(breach) {
          list.contains(paths, breach.path)
          || breach.path == real_time_rule.list_path
        })
          as {
            row.reason
            <> ": a breach of the list is at the list's path and the rest at the file's"
          }
      }
      Placed(places) -> {
        assert list.length(found) == list.length(places) as row.reason
        list.each(list.zip(found, places), fn(pair) {
          let #(breach, #(path, line, text)) = pair
          assert breach.path == path as row.reason
          assert breach.line == line as row.reason
          assert string.contains(breach.rule, text) as row.reason
        })
      }
    }
  })
}

pub fn no_test_file_breaks_a_row_of_the_real_time_rule_test() -> Nil {
  // Deadline: the bodies read the test directory once for the whole run, which the other
  // rules share; the four rows took under 2 s together in three runs alone.
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  rule_report.check_rows(
    rule: "real_time_rule",
    rows: list.map(real_time_rule.rules(), fn(rule) {
      #(real_time_rule.name(rule:), real_time_rule.real_breaches(rule:))
    }),
  )
}

pub fn the_real_time_exception_covers_only_the_wait_tests_file_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let bot_files =
    list.filter_map(real_time_rule.genuine_real_time(), fn(exception) {
      case string.starts_with(exception.path, "test/bots/tutorial_bot") {
        True -> Ok(exception.path)
        False -> Error(Nil)
      }
    })
  assert bot_files == ["test/bots/tutorial_bot_wait_test.gleam"]
    as "only the file of the two tests that plant a read bound is exempt; the file of the bot's other tests is read as every test file is"
}

pub fn the_limit_is_60_seconds_and_no_owned_test_deadline_is_over_it_test() -> Nil {
  // Deadline: the planted files are parsed in memory and the test folder is read once, as
  // the other rows do; under 2 s in three runs alone.
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  assert owned_test.runner_limit_ms == 60_000
    as "the runner ends a test at 60 s (unitest's own default limit), and the rule below reads the same constant"
  let limit =
    real_time_rule.DeadlineLimit(limit_ms: 60_000, long: [], part_limits: [])
  let planted_file =
    planted.file("test/planted_test.gleam", [
      "import tools/owned_test", "", "pub fn at_the_limit_test() {",
      "  use <- owned_test.run(60_000)", "  assert 1 == 1", "}", "",
      "pub fn over_the_limit_test() {", "  use <- owned_test.run(60_001)",
      "  assert 1 == 1", "}", "", "pub fn far_over_test() {",
      "  use <- owned_test.run(120_000)", "  assert 1 == 1", "}", "",
      "pub fn plain_digits_test() {", "  use <- owned_test.run(61000)",
      "  assert 1 == 1", "}", "", "pub fn short_test() {",
      "  use <- owned_test.run(5000)", "  assert 1 == 1", "}", "",
      "pub fn a_call_test() {", "  owned_test.run(90_000, fn() { 1 })", "}", "",
      "pub fn by_name_test() {", "  let wait = 90_000",
      "  use <- owned_test.run(wait)", "  assert 1 == 1", "}",
    ])
  assert planted.lines(
      real_time_rule.breaches(rule: limit, files: [planted_file]),
    )
    == [9, 14, 19, 29]
    as "a literal deadline over 60 s is a breach at its call, written with or without underscores or as a plain call; one at the limit, under it or given by a name is not"
  assert real_time_rule.real_breaches(rule: real_time_rule.deadline_limit())
    == []
    as "no `owned_test.run` under test/ asks for more than the runner's limit, but the listed tests"
}

pub fn a_listed_test_is_named_with_its_part_its_measured_time_and_its_reason_test() -> Nil {
  // Deadline: planted files are parsed in memory and the test folder is read once; under 2 s.
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  let long = fn(function) {
    real_time_rule.LongTest(
      path: "test/planted_test.gleam",
      function:,
      part: "bot-measure",
      measured_ms: 73_000,
      reason: "one measure",
    )
  }
  let limit =
    real_time_rule.DeadlineLimit(
      limit_ms: 60_000,
      long: [long("listed_test"), long("listed_over_test")],
      part_limits: [
        real_time_rule.PartLimit("bot-measure", 200_000, ["another_test"]),
        real_time_rule.PartLimit("bot-measure", 110_000, [
          "listed_test", "listed_over_test",
        ]),
      ],
    )
  let planted_file =
    planted.file("test/planted_test.gleam", [
      "import tools/owned_test", "import unitest", "", "pub fn listed_test() {",
      "  use <- owned_test.run(110_000)",
      "  use <- unitest.tag(\"bot_measure\")", "  assert 1 == 1", "}", "",
      "pub fn listed_over_test() {", "  use <- owned_test.run(110_001)",
      "  use <- unitest.tag(\"bot_measure\")", "  assert 1 == 1", "}", "",
      "pub fn unlisted_test() {", "  use <- owned_test.run(110_000)",
      "  assert 1 == 1", "}",
    ])
  assert planted.lines(
      real_time_rule.breaches(rule: limit, files: [planted_file]),
    )
    == [11, 17]
    as "a deadline over the runner's limit is a breach unless its test is listed, and a listed test's is a breach over the limit of the row that names it"
  let real = real_time_rule.long_tests()
  // The own time `check` holds a test to that no row names (`slow_milliseconds`).
  let slow_ms = fn(part) {
    case part {
      "world-data" -> 60_000
      _ -> 20_000
    }
  }
  assert list.map(real, fn(row) {
      #(row.function, row.part, row.measured_ms > slow_ms(row.part))
    })
    == [
      #(
        "six_exile_bots_on_fresh_servers_match_the_baseline_and_the_medic_reaches_the_landing_test",
        "bot-measure-exile",
        True,
      ),
      #(
        "six_dominion_bots_on_fresh_servers_match_the_baseline_and_the_medic_reaches_the_landing_test",
        "bot-measure-dominion",
        True,
      ),
      #("gate_part_runs_on_fresh_databases_test", "vendor-sweep", True),
      #(
        "the_walker_gets_past_the_creatures_that_stopped_it_test",
        "quest-walk",
        True,
      ),
      #(
        "the_walker_completes_a_quest_given_by_a_retail_stand_test",
        "quest-walk",
        True,
      ),
      #(
        "the_route_bot_kills_every_unit_that_strikes_it_at_level_46_test",
        "quest-walk",
        True,
      ),
      #(
        "the_committed_files_are_what_the_generator_makes_from_the_client_test",
        "client-suite",
        True,
      ),
      #("no_started_trainer_fights_on_sight_test", "world-data", True),
      #(
        "the_coverage_run_lists_the_receiver_gaps_with_their_counts_test",
        "world-data",
        True,
      ),
      #(
        "the_coverage_measure_lists_what_the_placement_does_for_each_linked_collect_objective_test",
        "world-data",
        True,
      ),
      #(
        "the_coverage_run_states_no_service_link_leave_outs_and_names_the_portal_test",
        "world-data",
        True,
      ),
      #("every_bind_place_names_a_world_row_test", "world-data", True),
      #(
        "every_creature2_row_summons_the_same_after_the_drop_test",
        "world-data",
        True,
      ),
      #(
        "over_retail_non_routed_spawns_55_unit_chords_at_six_angles_stay_within_two_test",
        "world-data",
        True,
      ),
      #(
        "every_spell_whose_target_row_masks_no_state_passes_the_target_check_test",
        "world-data",
        True,
      ),
      #("the_bound_contains_the_sampled_walk_test", "world-data", True),
      #(
        "every_remaining_caster_no_target_line_has_a_reason_or_a_gap_test",
        "world-data",
        True,
      ),
      #(
        "the_whole_world_database_starts_the_decoded_number_of_spawns_in_each_world_test",
        "spawn-counts",
        True,
      ),
      #(
        "every_place_loads_beside_the_world_database_test",
        "spawn-counts",
        True,
      ),
      #(
        "the_real_server_boots_and_a_bot_plays_the_opening_test",
        "real-process",
        True,
      ),
      #(
        "the_real_server_with_a_record_directory_writes_health_reports_that_count_through_its_registered_handler_test",
        "real-process",
        True,
      ),
      #("state_sh_only_reads_test", "real-process", True),
      #(
        "the_soak_launcher_decides_each_start_and_stop_case_test",
        "real-process",
        True,
      ),
    ]
    as "the tests that may run over 20 s alone (60 s in world-data) are listed, each in its part, with a measured time over it"
  assert list.all(real, fn(row) { row.reason != "" })
    as "each listed test states its reason"
  let limits = real_time_rule.part_limits(check_text: source.read("check"))
  assert list.map(limits, fn(row) { row.part })
    == [
      "bot-measure-exile",
      "bot-measure-dominion",
      "vendor-sweep",
      "quest-walk",
      "quest-walk",
      "client-suite",
      "world-data",
      "spawn-counts",
      "real-process",
    ]
    as "the rows of `check`'s part limits: the parts of the listed tests and no other, since the item sweep's one-time build is made before the runner's limit starts counting"
  let parts = list.map(limits, fn(row) { row.part }) |> list.unique
  list.each(parts, fn(part) {
    assert list.filter(limits, fn(row) { row.part == part })
      |> list.flat_map(fn(row) { row.tests })
      |> list.sort(string.compare)
      == list.filter_map(real, fn(long) {
        case long.part == part {
          True -> Ok(long.function)
          False -> Error(Nil)
        }
      })
      |> list.sort(string.compare)
      as {
        "the tests check's rows of "
        <> part
        <> " name are the listed tests of that part"
      }
  })
  list.each(real, fn(row) {
    let assert Ok(entry) =
      list.find(limits, fn(entry) {
        entry.part == row.part && list.contains(entry.tests, row.function)
      })
      as { row.function <> " is named by no row of its part" }
    // The header of part_limits in `check`: three times the longest test the row's part lists.
    // spawn-counts runs a test of world-data under that part's limit, since its run loads the
    // world.
    let measured_in = case row.part {
      "spawn-counts" -> "world-data"
      part -> part
    }
    let longest =
      list.fold(real, 0, fn(most, other) {
        case other.part == measured_in {
          True -> int.max(most, other.measured_ms)
          False -> most
        }
      })
    assert entry.limit_ms <= longest * 3
      as {
        row.part
        <> "'s limit is not within three times its longest listed test's measured time"
      }
    assert entry.limit_ms > row.measured_ms
      as { row.part <> "'s limit is not over its listed test's measured time" }
  })
}

pub fn a_listed_test_must_exist_and_carry_its_parts_tag_test() -> Nil {
  // Deadline: planted files are parsed in memory; under 1 s.
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  let long = fn(function, part) {
    real_time_rule.LongTest(
      path: "test/planted_test.gleam",
      function:,
      part:,
      measured_ms: 73_000,
      reason: "one measure",
    )
  }
  let limit =
    real_time_rule.DeadlineLimit(
      limit_ms: 60_000,
      long: [
        long("listed_test", "bot-measure"),
        long("untagged_test", "bot-measure"),
        long("other_tag_test", "bot-measure"),
        long("tags_test", "world-data"),
        long("rows_test", "client-suite"),
        long("gone_test", "bot-measure"),
      ],
      part_limits: [
        real_time_rule.PartLimit("bot-measure", 110_000, []),
        real_time_rule.PartLimit("world-data", 110_000, []),
        real_time_rule.PartLimit("client-suite", 110_000, []),
      ],
    )
  let planted_file =
    planted.file("test/planted_test.gleam", [
      "import tools/owned_test", "import unitest", "", "pub fn listed_test() {",
      "  use <- owned_test.run(5000)", "  use <- unitest.tag(\"bot_measure\")",
      "  assert 1 == 1", "}", "", "pub fn untagged_test() {",
      "  use <- owned_test.run(5000)", "  assert 1 == 1", "}", "",
      "pub fn other_tag_test() {", "  use <- owned_test.run(5000)",
      "  use <- unitest.tag(\"world_data\")", "  assert 1 == 1", "}", "",
      "pub fn tags_test() {", "  use <- owned_test.run(5000)",
      "  use <- unitest.tags([\"serial\", \"world_data\"])", "  assert 1 == 1",
      "}", "", "pub fn rows_test() {", "  use <- owned_test.run(5000)",
      "  use <- unitest.tag(\"client_rows\")", "  assert 1 == 1", "}",
    ])
  assert planted.lines(
      real_time_rule.breaches(rule: limit, files: [planted_file]),
    )
    == [1, 10, 15]
    as "a listed test that is not in its file, that has no tag or that has another part's tag is a breach (line 1 for the one that is missing); a test with its part's tag among several, and client-suite's tag client_rows, are not"
}

pub fn every_test_function_calls_owned_test_run_test() -> Nil {
  // The shard rule skips a test inside `owned_test.run`, so a test that never calls it
  // would run in every shard. The `TestBody` rule already refuses such a test; this row
  // holds that the real tree has none, and is the reason the shard rule may depend on it.
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  assert real_time_rule.real_breaches(rule: real_time_rule.TestBody) == []
    as "every public test function under test/ calls `owned_test.run`"
}
