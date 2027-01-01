//// The real-time rule: what a test may not do about time and order. Its one table is
//// `Rule`: the real-clock scan (`RealClock`), a probe of an eventual state outside
//// `event_wait.until` (`EventualProbe`), a test body outside `owned_test.run` (`TestBody`),
//// a pong read outside the list (`PongBarrier`) and a look at a mailbox without waiting
//// outside `already_there` (`ReceiveBound`); each is described where its section starts.
////
//// The real-clock rule: a test file under `test/` names no source of real time
//// and sets no short deadline in a setting a process runs by, unless it is on
//// the exception list with its reason. A test on the real clock fails by the
//// machine's load, not by its code (the writing-tests skill), so a new one is
//// refused where it is written.
////
//// ```
//// test file ──► Part A: a source of real time, or a call  ┐
////                       of a support function that starts │
////                       one (`entry_points`)              │
////          ──► Part B: a literal deadline < 30 s          ├─► breaches
//// .erl file ──► a timer, a sleep, a timed receive         ┘      │
////                                                                 ▼
//// exception list ──► a listed file with a breach is clean; a listed file
////                    with none left (or none at all) is itself a breach
//// ```
////
//// Part A, the sources of real time, in any file under `test/` (a support
//// module too, so a helper cannot hide one):
//// - a reference to `service_shell.real_time`, `script.operating_system`,
////   `script.operating_system_timer`, `process.send_after`, `process.sleep` or
////   the dashboard's `subscribers.send_after`, each of which runs a process on
////   the operating system's timers or sleeps;
//// - a `process.receive` or `process.selector_receive` whose bound is not the
////   literal 0, and a `socket_read.Within`, which wait a real time;
//// - an import of `serving_node`, `fresh_node` or `real_start_node`, which
////   start the release's own processes on the node's clock;
//// - a call of a function in `entry_points`: the functions of `login_support`
////   that hand out the server's own settings, which carry the operating system's
////   script, real service time and production deadlines. A file that calls one
////   is on the real clock though its own text names no source, so it is listed
////   like a file that names one.
////
//// An Erlang file under `test/` that calls `erlang:send_after`,
//// `erlang:start_timer`, `timer:sleep`, `timer:send_after`,
//// `timer:send_interval`, `timer:apply_after` or `timer:apply_interval`, or has
//// a receive with a timeout other than 0 or `infinity`, is a breach too.
////
//// Part B, short real deadlines: in the settings whose fields a process takes
//// as a deadline at run time (`server.Settings`' send deadline, `server.World`'s
//// Maps call, `readiness.Settings`' two waits, `world_map_registry.find_or_start`'s
//// deadline, and the ask deadline of each connection's settings in a file that
//// builds a `server.Served` listener), a literal below the test's own deadline
//// of 30 s (`owned_test.run`'s) can pass while the test runs. A millisecond
//// number that a rule takes as data (an idle stop, a respawn time, the ask
//// deadline in a pure rule test) is no deadline and is not read.
////
//// The exception list (`genuine_real_time`) holds the files that check real time
//// itself, each with its reason. A listed file with nothing left is a breach, so
//// the list cannot go stale.
////
//// What the rule does not catch:
//// - A support function that starts the real clock and is not in
////   `entry_points`. A support module that names a source itself is read (and
////   is listed), but a test that calls it is caught only for the functions
////   named. The waits of `event_wait`, `readiness_support` and `owned_test`
////   are not named: each ends by its own condition or by the test's deadline.
//// - An ask whose wait the node's own time counts. The shells count an ask's
////   deadline from the node's time, which the driven clock leaves alone, so a
////   test of an ask that passes its deadline waits that time in real
////   milliseconds, given as the byte of a command, not as a source: the three
////   deadline tests of `ask_test` and `world_map_registry_test`'s wait 300 ms
////   and 1 s, `account_store_test`'s waits 300 ms and `wire_replay_test`'s
////   ask of 200 ms ends at its deadline. Each asserts only that at least that
////   long has passed, or the bytes the outcome gives, against a target that
////   never answers.
//// - A wait of the node's own time on an ask's bound or a stop's bound, through
////   `ask_support.let_pass`, which polls the node's clock until `ms` have passed
////   and names no source, so the rule does not see it, and through waits that
////   end at a bound the shells count: `ask_test`'s stop rows let 300 ms pass
////   with the exit in the connection's mailbox and then wait the stop's 500 ms
////   budget, `asking_test`'s deadline and bound tests wait from 200 ms to 3 s of
////   the node's clock (the second-exit test also lets 1.5 s pass before its
////   disturbance), and `game_wire_stop_bound_test` waits the stop's real 3 s
////   budget on the real tree.
//// - The replay's wait. Every replay takes the bound of its waits as a setting
////   (`wire_replay.replay`'s `wait_ms`, a labelled argument, not read here).
////   The tests pass `ask_support.beyond_the_test_ms`, which no test reaches, and
////   five tests of `wire_replay_test` pass `wire_replay_support.give_up_wait_ms`,
////   5 s of real time, through `run_giving_up` and `run_giving_up_with`; each
////   fails by that bound, against a target that never answers, and asserts no
////   time. `wire_replay_test` is not listed, since it names no source, so a
////   new test that calls those two functions is not caught.
//// - The database client's own timers. `account_store_test`'s test with no
////   database gives pog a queue target of 50 ms and a queue interval of 100 ms,
////   which count the node's time and which no rule reads; its outcome
////   (`unavailable`) is the same on a slow machine.
//// - A shutdown deadline: Part B reads no `shutdown_ms` literal. The driven
////   listeners take their shutdown from `ask_support.driven_settings`, and a test
////   that must end a child as a supervisor's timer does sends the exit itself.
//// - A file on `genuine_real_time` is exempt as a whole. `application_test` and
////   `readiness_test` also hold tests on the real clock that the reason does
////   not name, and a new real-clock test added to one of them, or to any listed
////   file, is not caught.
//// - Part B reads a literal. A short deadline given through a variable, a
////   module constant or a punned label is not read, and neither is a time given
////   to `process.call` or `actor.call`.

import code_rule/erlang_calls
import code_rule/list_file
import code_rule/repository
import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import tools/owned_test

/// A file the rule does not read, and why.
pub type Exception {
  Exception(path: String, reason: String)
}

/// A function of a support module under `test/` that starts something on the
/// real clock, and what makes it real time.
pub type EntryPoint {
  EntryPoint(module: String, function: String, because: String)
}

/// The functions of the support modules that hand out the settings of the
/// server's own start, with what makes them real time. A test file that calls
/// one is on the real clock, whatever its own text names.
pub fn entry_points() -> List(EntryPoint) {
  let settings =
    "its settings serve on the operating system's script with real service time and the server's own deadlines"
  [
    EntryPoint("support/login_support", "servers_settings", settings),
    EntryPoint("support/login_support", "servers_settings_over", settings),
  ]
}

/// The test's own deadline, `owned_test.run`'s upper limit: a deadline below it
/// can pass while the test runs.
const test_deadline_ms = 30_000

/// A function (or constructor) of a module, as `module` and `name`.
const sources_of_real_time = [
  #("genesis_prime/platform/service/shell", "real_time"),
  #("genesis_prime/platform/socket/script", "operating_system"),
  #("genesis_prime/platform/socket/script", "operating_system_timer"),
  #("gleam/erlang/process", "send_after"),
  #("gleam/erlang/process", "sleep"),
  #("tools/dashboard/subscribers", "send_after"),
  #("bots/socket_read", "Within"),
]

/// The functions that wait for a message a bounded time, whose last argument,
/// or `within:`, is the bound.
const bounded_receives = ["receive", "selector_receive"]

/// The test modules that start the release's own processes.
const node_modules = [
  "root/serving_node",
  "support/fresh_node",
  "root/real_start_node",
]

/// A constructor or function of a module, the fields or arguments of it that a
/// process takes as a deadline, and where they are read: in any file, or only in
/// a file that names `server.Served`, which is where a connection's settings
/// reach a running listener. A pure rule test builds the same settings and
/// takes the deadline as data, with no timer.
type Deadline {
  Deadline(module: String, name: String, fields: List(String), where: Where)
}

type Where {
  Anywhere
  WithAServedListener
}

const deadlines = [
  Deadline(
    "genesis_prime/root/server",
    "Settings",
    ["send_deadline_ms"],
    Anywhere,
  ),
  Deadline("genesis_prime/root/server", "World", ["maps_call_ms"], Anywhere),
  Deadline(
    "genesis_prime/platform/readiness",
    "Settings",
    ["within_ms", "attempt_ms"],
    Anywhere,
  ),
  Deadline(
    "genesis_prime/platform/login/sts_connection",
    "Settings",
    ["ask_deadline_ms"],
    WithAServedListener,
  ),
  Deadline(
    "genesis_prime/platform/login/auth_connection",
    "Settings",
    ["ask_deadline_ms"],
    WithAServedListener,
  ),
  Deadline(
    "genesis_prime/connection/state",
    "Settings",
    ["ask_deadline_ms"],
    WithAServedListener,
  ),
  Deadline(
    "genesis_prime/map/registry",
    "find_or_start",
    ["deadline_ms"],
    Anywhere,
  ),
]

/// An Erlang function that starts a timer or sleeps.
const erlang_timers = [
  #("erlang", "send_after"),
  #("erlang", "start_timer"),
  #("timer", "sleep"),
  #("timer", "send_after"),
  #("timer", "send_interval"),
  #("timer", "apply_after"),
  #("timer", "apply_interval"),
]

/// Each source of real time and each short deadline a Gleam file names, at its
/// line, in line order.
pub fn clock_breaches(file: SourceFile) -> List(Breach) {
  let module = syntax.parse(file)
  list.flatten([
    named_sources(module),
    unbounded_receives(module),
    node_imports(file),
    entry_point_calls(module),
    short_deadlines(module),
  ])
  |> list.map(fn(found) {
    let #(offset, rule) = found
    Breach(path: file.path, line: syntax.line_of(file.text, offset), rule:)
  })
  |> list.sort(fn(first, second) { int.compare(first.line, second.line) })
}

/// Each timer, sleep or timed receive an Erlang file names, at its line.
pub fn erlang_breaches(file: SourceFile) -> List(Breach) {
  let timers =
    list.flat_map(erlang_timers, fn(timer) {
      let #(module, function) = timer
      erlang_calls.lines(file.text, [erlang_calls.Target(module, function)])
      |> list.map(fn(line) { #(line, module <> ":" <> function) })
    })
  let receives =
    list.map(erlang_calls.timed_receive_lines(file.text), fn(line) {
      #(line, "a receive with a timeout other than 0")
    })
  list.append(timers, receives)
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  |> list.map(fn(found) {
    Breach(
      path: file.path,
      line: found.0,
      rule: "names real time (" <> found.1 <> ")",
    )
  })
}

/// Each file that breaks the rule and is not listed, each listed file that
/// holds no breach, and each listed path that is no file under `test/`.
pub fn breaches_outside(
  listed listed: List(Exception),
  gleam_files gleam_files: List(SourceFile),
  erlang_files erlang_files: List(SourceFile),
) -> List(Breach) {
  let found =
    list.append(
      list.map(gleam_files, fn(file) { #(file.path, clock_breaches(file)) }),
      list.map(erlang_files, fn(file) { #(file.path, erlang_breaches(file)) }),
    )
  let listed_paths = list.map(listed, fn(exception) { exception.path })
  let by_file =
    list.flat_map(found, fn(entry) {
      let #(path, file_breaches) = entry
      case list.contains(listed_paths, path), file_breaches {
        True, [] -> [
          Breach(
            path:,
            line: 1,
            rule: "is on the exception list and holds no source of real time",
          ),
        ]
        True, [_, ..] -> []
        False, _ -> file_breaches
      }
    })
  let missing =
    list.filter_map(listed_paths, fn(path) {
      case list.any(found, fn(entry) { entry.0 == path }) {
        True -> Error(Nil)
        False ->
          Ok(Breach(
            path:,
            line: 1,
            rule: "is on the exception list and is not a file under test/",
          ))
      }
    })
  list.append(by_file, missing)
}

/// The offset of each reference to a named source of real time, with its rule.
fn named_sources(module: glance.Module) -> List(#(Int, String)) {
  list.flat_map(sources_of_real_time, fn(source) {
    let #(from, name) = source
    syntax.references_to(module:, from: [from], named: [name])
    |> list.map(fn(reference) {
      #(
        syntax.location_of(reference).start,
        "names real time (" <> short_name(from) <> "." <> name <> ")",
      )
    })
  })
}

fn short_name(module: String) -> String {
  module
  |> string.split("/")
  |> list.last
  |> option.from_result
  |> option.unwrap(module)
}

/// The offset of each reference to `process.receive` or
/// `process.selector_receive` that is not the function of a call whose bound is
/// the literal 0.
fn unbounded_receives(module: glance.Module) -> List(#(Int, String)) {
  let looks =
    syntax.calls(module)
    |> list.filter_map(fn(call) {
      case
        syntax.argument(
          arguments: call.arguments,
          label: "within",
          position: syntax.LastArgument,
        )
      {
        Some(glance.Int(value: "0", ..)) -> Ok(call.function.start)
        Some(_) | None -> Error(Nil)
      }
    })
  syntax.references_to(
    module:,
    from: ["gleam/erlang/process"],
    named: bounded_receives,
  )
  |> list.map(syntax.location_of)
  |> list.filter(fn(location) { !list.contains(looks, location.start) })
  |> list.map(fn(location) {
    #(
      location.start,
      "names real time (a receive whose bound is not the literal 0)",
    )
  })
}

/// The offset of each reference to an entry point of a support module, with its
/// rule.
fn entry_point_calls(module: glance.Module) -> List(#(Int, String)) {
  list.flat_map(entry_points(), fn(entry) {
    let EntryPoint(module: from, function:, because:) = entry
    syntax.references_to(module:, from: [from], named: [function])
    |> list.map(fn(reference) {
      #(
        syntax.location_of(reference).start,
        "names real time ("
          <> from
          <> "."
          <> function
          <> ", which "
          <> because
          <> ")",
      )
    })
  })
}

/// The offset of each import of a module that starts the release's processes.
fn node_imports(file: SourceFile) -> List(#(Int, String)) {
  list.filter_map(syntax.import_offsets(file), fn(found) {
    case list.contains(node_modules, found.1) {
      True ->
        Ok(#(found.0, "names real time (the import of " <> found.1 <> ")"))
      False -> Error(Nil)
    }
  })
}

/// The offset of each literal deadline below the test's own, in a call or a
/// record update of a constructor or function that takes a deadline.
fn short_deadlines(module: glance.Module) -> List(#(Int, String)) {
  let expressions = syntax.expressions(module)
  let serves =
    syntax.references_to(module:, from: ["genesis_prime/root/server"], named: [
      "Served",
    ])
    != []
    || updates_served(module:, expressions:)
  let read =
    list.filter(deadlines, fn(deadline) {
      case deadline.where {
        Anywhere -> True
        WithAServedListener -> serves
      }
    })
  list.flat_map(read, fn(deadline) {
    let Deadline(module: from, name:, fields:, ..) = deadline
    let function_spans =
      syntax.references_to(module:, from: [from], named: [name])
      |> list.map(syntax.location_of)
    let qualifiers = syntax.qualifiers_of(module:, from:)
    list.flat_map(expressions, fn(expression) {
      case expression {
        glance.Call(function:, arguments:, ..) ->
          case list.contains(function_spans, syntax.span_of(function)) {
            True -> short_in_arguments(arguments, fields)
            False -> []
          }
        glance.RecordUpdate(
          module: Some(qualifier),
          constructor:,
          fields: set,
          ..,
        ) ->
          case constructor == name && list.contains(qualifiers, qualifier) {
            True -> short_in_updates(set, fields)
            False -> []
          }
        glance.RecordUpdate(module: None, constructor:, fields: set, ..) ->
          case
            constructor == name && imported_unqualified(module:, from:, name:)
          {
            True -> short_in_updates(set, fields)
            False -> []
          }
        glance.Int(..)
        | glance.Float(..)
        | glance.String(..)
        | glance.Variable(..)
        | glance.NegateInt(..)
        | glance.NegateBool(..)
        | glance.Block(..)
        | glance.Panic(..)
        | glance.Todo(..)
        | glance.Tuple(..)
        | glance.List(..)
        | glance.Fn(..)
        | glance.FieldAccess(..)
        | glance.TupleIndex(..)
        | glance.FnCapture(..)
        | glance.BitString(..)
        | glance.Case(..)
        | glance.BinaryOperator(..)
        | glance.Echo(..) -> []
      }
    })
  })
}

/// Whether the module updates a `server.Served` (`server.Served(..row, settings:)`):
/// the update names the listener as much as a call of its constructor does, and a
/// test that cuts a connection's deadline reaches the listener only by it.
fn updates_served(
  module module: glance.Module,
  expressions expressions: List(glance.Expression),
) -> Bool {
  let from = "genesis_prime/root/server"
  let qualifiers = syntax.qualifiers_of(module:, from:)
  list.any(expressions, fn(expression) {
    case expression {
      glance.RecordUpdate(module: Some(qualifier), constructor: "Served", ..) ->
        list.contains(qualifiers, qualifier)
      glance.RecordUpdate(module: None, constructor: "Served", ..) ->
        imported_unqualified(module:, from:, name: "Served")
      _ -> False
    }
  })
}

fn imported_unqualified(
  module module: glance.Module,
  from from: String,
  name name: String,
) -> Bool {
  list.any(module.imports, fn(definition) {
    definition.definition.module == from
    && list.any(definition.definition.unqualified_values, fn(value) {
      value.name == name && value.alias == None
    })
  })
}

fn short_in_arguments(
  arguments: List(glance.Field(glance.Expression)),
  fields: List(String),
) -> List(#(Int, String)) {
  list.filter_map(arguments, fn(argument) {
    case argument {
      glance.LabelledField(label:, item:, ..) ->
        short_deadline(label:, item:, fields:)
      glance.UnlabelledField(..) | glance.ShorthandField(..) -> Error(Nil)
    }
  })
}

fn short_in_updates(
  updates: List(glance.RecordUpdateField(glance.Expression)),
  fields: List(String),
) -> List(#(Int, String)) {
  list.filter_map(updates, fn(update) {
    case update.item {
      Some(item) -> short_deadline(label: update.label, item:, fields:)
      None -> Error(Nil)
    }
  })
}

/// The offset and rule of a field that is one of the deadline fields and given
/// a literal below the test's deadline, or that is a literal this rule cannot
/// read as a plain number.
fn short_deadline(
  label label: String,
  item item: glance.Expression,
  fields fields: List(String),
) -> Result(#(Int, String), Nil) {
  case list.contains(fields, label), item {
    True, glance.Int(location:, value:) ->
      case int.parse(string.replace(value, "_", "")) {
        Ok(milliseconds) if milliseconds >= test_deadline_ms -> Error(Nil)
        Ok(_) | Error(Nil) ->
          Ok(#(
            location.start,
            "sets "
              <> label
              <> " to the literal "
              <> value
              <> ", below the test's deadline of "
              <> int.to_string(test_deadline_ms)
              <> " ms",
          ))
      }
    True, _ | False, _ -> Error(Nil)
  }
}

/// The files that check real time itself, or run the release's own start,
/// each with its reason. They stay on the list for good.
pub fn genuine_real_time() -> List(Exception) {
  [
    Exception(
      "test/bots/tutorial_bot_wait_test.gleam",
      "checks that the bot's read of a server that writes nothing ends the run in a crash, never in a stop: the read's bound, `socket_read.Within`, is what it plants",
    ),
    Exception(
      "test/root/migration_start_test.gleam",
      "starts the release's own node, whose processes cannot take the test's clock",
    ),
    Exception(
      "test/root/sigterm_test.gleam",
      "starts the release's own node, whose processes cannot take the test's clock",
    ),
    Exception(
      "test/root/real_start_test.gleam",
      "starts the release's own node, whose processes cannot take the test's clock",
    ),
    Exception(
      "test/root/runner_timeout_test.gleam",
      "starts the test program in a VM of its own to see the runner end a test that hangs at its limit, which only a real wait of the runner can show",
    ),
    Exception(
      "test/root/table_loader/table_load_test.gleam",
      "starts a node of its own, whose processes cannot take the test's clock",
    ),
    Exception(
      "test/shared/spell/table_value_test.gleam",
      "starts a node of its own, whose processes cannot take the test's clock",
    ),
    Exception(
      "test/platform/service/service_shell_server_time_test.gleam",
      "checks the server's own time: the node's clock for a stamped message and hooks that do nothing",
    ),
    Exception(
      "test/root/fixed_seed_test.gleam",
      "starts a node of its own, whose connections' seeds the test reads",
    ),
    Exception(
      "test/root/serving_node.gleam",
      "serves the tree on a node of its own, on the operating system's script and real service time with short deadlines (real_settings), and the readiness settings the release's start gives",
    ),
    Exception(
      "test/root/application_test.gleam",
      "its root-application test starts the node's application on a node of its own",
    ),
    Exception(
      "test/platform/readiness_test.gleam",
      "checks the wait for the database, which counts the monotonic clock (genesis_prime/platform/readiness)",
    ),
    Exception(
      "test/platform/readiness_support.gleam",
      "the wait for the database that every tree start makes (login_support.started_from) and the readiness tests use: its window, attempts and pauses count the node's monotonic clock, since the database is a process outside the tree that no driven clock reaches",
    ),
    Exception(
      "test/root/content/content_load_test.gleam",
      "checks that the content load asks again after a window with no answer passes, a real wait of the readiness ask, and what pgo's query deadline counts, a real wait of a holder that keeps the only connection for a time",
    ),
    Exception(
      "test/tools/owned_test.gleam",
      "the test runner's own deadline, which waits a real time for the test's body",
    ),
    Exception(
      "test/support/event_wait.gleam",
      "the wait for an event no clock causes, such as a pool's first connection",
    ),
    Exception(
      "test/support/second_login.gleam",
      "the live check's second login, run by hand against the running server on its default ports: its reads of the game server's bytes are bounded by real time, since no driven clock reaches a server in another node",
    ),
    Exception(
      "test/root/connection_script_test.gleam",
      "its four tests of the server's own script check the system seed, the node's monotonic reading, the operating system's timer and the readings the script gives the wire recorder",
    ),
    Exception(
      "test/support/late_sends_support.gleam",
      "holds the maps' sends to one connection back by a real time (a forwarder), the late map that makes a race between a viewer's picture and the moves told to it happen on demand: no driven clock reaches a send between two processes of the tree, and the tests that use it assert what holds whatever the timing",
    ),
    Exception(
      "test/root/game_wire_settled_test.gleam",
      "holds a map's send by a real sleep inside the map's own process, to show that the settled read waits for a participant that is slow to send: no driven clock reaches a send, and the read's frames do not depend on how long the sleep is",
    ),
    Exception(
      "test/root/world_map_registry_test.gleam",
      "checks Maps' deadlines passing on the node's time against a Maps that never answers",
    ),
    Exception(
      "test/root/game_wire_info_test.gleam",
      "checks a character lookup's ask deadline passing on the node's time (the shells count an ask's deadline on it, which the driven clock leaves alone) against a store whose read waits for a lock of the test's own, with the deadline cut to 1,000 ms; each wait for the lock to hold a statement ends by a count the database reports or fails at a bound no passing test reaches",
    ),
    Exception(
      "test/root/server_test.gleam",
      "its settings tests read the server's own settings (login_support.servers_settings), which carry the operating system's script, real service time and production deadlines by design; they start no process",
    ),
    Exception(
      "test/root/sitting_test.gleam",
      "its settings tests read the server's own settings (login_support.servers_settings) to check what a sitting changes in them; they start no process",
    ),
    Exception(
      "test/root/serving_node_ffi.erl",
      "the wait for a node's output that ends at the node's age limit is a timed receive on the node's own clock: a node that hangs prints nothing, so no event ends the wait",
    ),
    Exception(
      "test/support/literal_area_ffi.erl",
      "samples the VM's literal allocator on a process of its own; no test waits on it",
    ),
  ]
}

/// Every listed file.
pub fn exceptions() -> List(Exception) {
  genuine_real_time()
}

// ── The rows of the real-time rule ──────────────────────────────────────────

/// One row of the rule's table: what a test may not do about time and order.
pub type Rule {
  /// The real-clock scan above over the Gleam and Erlang files, with the files it does not
  /// read (`exceptions`).
  RealClock(exceptions: List(Exception))
  /// A probe of an eventual state (a monitor, a queued message, a closed port) outside a
  /// closure given to `event_wait.until`, which looks again until the state holds.
  EventualProbe
  /// A public test function that does not start with `use <- owned_test.run(`.
  TestBody
  /// A call of `owned_test.run` whose deadline is a literal over `limit_ms`, the runner's
  /// limit on one test: the runner ends such a test at the limit, so a longer deadline
  /// would never be reached.
  DeadlineLimit(
    limit_ms: Int,
    long: List(LongTest),
    part_limits: List(PartLimit),
  )
  /// A pong read (`game_client.read_until_pong`, `read_through_pong`) in a function not on
  /// the list `listed`, a listed function that reads none, and a list that is not exactly
  /// `most_rows` long, in order, once each.
  PongBarrier(listed: List(Listed), most_rows: Int)
  /// A look at a mailbox with no wait, outside `support/already_there`, in a Gleam or an
  /// Erlang test file, and a call of that helper whose reason is not a plain string; the
  /// functions in `exceptions` may make one look each.
  ReceiveBound(exceptions: List(BoundException))
}

/// A function that may make one look at a mailbox with no wait, and why.
pub type BoundException {
  BoundException(path: String, function: String, reason: String)
}

/// The functions that may look at a mailbox without the helper, each once.
pub fn receive_exceptions() -> List(BoundException) {
  [
    BoundException(
      "test/tools/owned_test.gleam",
      "wait",
      "the runner's own wait, bounded by the time left of the test's deadline",
    ),
    BoundException(
      "test/support/spawn_watch_ffi.erl",
      "drain",
      "runs after `erlang:trace_delivered(all)` and its `{trace_delivered, all, Ref}` reply, which guarantee that every trace message sent before it is delivered, for each process `set_on_spawn` traces",
    ),
  ]
}

/// The rows the real tests are checked against: the pong list read from its file.
pub fn rules() -> List(Rule) {
  [
    RealClock(exceptions: exceptions()),
    EventualProbe,
    TestBody,
    deadline_limit(),
    PongBarrier(listed: parse_list(text: source.read(list_path)), most_rows:),
    ReceiveBound(exceptions: receive_exceptions()),
  ]
}

/// The name a row's fire line carries.
pub fn name(rule rule: Rule) -> String {
  case rule {
    RealClock(..) -> "real clock"
    EventualProbe -> "eventual probe"
    TestBody -> "test body"
    DeadlineLimit(..) -> "deadline limit"
    PongBarrier(..) -> "pong barrier"
    ReceiveBound(..) -> "receive bound"
  }
}

/// Every place the files break the row. The real-clock row reads the Gleam files and the
/// Erlang files (`.erl`) given together.
pub fn breaches(
  rule rule: Rule,
  files files: List(SourceFile),
) -> List(Breach) {
  case rule {
    RealClock(exceptions:) -> {
      let #(erlang_files, gleam_files) =
        list.partition(files, fn(file) { string.ends_with(file.path, ".erl") })
      breaches_outside(listed: exceptions, gleam_files:, erlang_files:)
    }
    EventualProbe -> list.flat_map(files, probe_breaches)
    TestBody -> list.flat_map(files, test_body_breaches)
    DeadlineLimit(limit_ms:, long:, part_limits:) ->
      list.flat_map(files, deadline_breaches(_, limit_ms, long, part_limits))
    PongBarrier(listed:, most_rows:) ->
      pong_breaches(files:, listed:, most_rows:)
    ReceiveBound(exceptions:) ->
      list.flat_map(files, receive_bound_breaches(_, exceptions))
  }
}

/// The files of the test directory a row reads.
pub fn real_files(rule rule: Rule) -> List(SourceFile) {
  case rule {
    RealClock(..) | ReceiveBound(..) ->
      list.append(
        repository.sources(["test"]),
        repository.erlang_sources(["test"]),
      )
    EventualProbe | TestBody | DeadlineLimit(..) | PongBarrier(..) ->
      repository.sources(["test"])
  }
}

/// The breaches of a row in the files of the test directory.
pub fn real_breaches(rule rule: Rule) -> List(Breach) {
  breaches(rule:, files: real_files(rule:))
}

// ── The eventual probes ─────────────────────────────────────────────────────
//
// A test looks at an eventual state only inside `event_wait.until`: a monitor a process
// sets, a message it takes from its mailbox, a port that closes becomes true some time
// after the event the test last saw, so an assert on it at that moment passes or fails by
// timing. Two probes are no breach outside a wait, since their state is not eventual: a
// probe of the test's own mailbox (`process.self()`), and a probe of a process
// `mailbox_support.settled` returned. A probe in a helper is a breach too: the helper
// cannot tell whether its caller waits, so the helper takes the wait inside itself.

/// The modules the probes belong to, and the probes of each.
const probes = [
  #("support/mailbox_support", [
    "monitored", "queued", "tagged", "tagged_by_reference", "call_waiting_from",
  ]),
  #("bots/login_client", ["refused"]),
]

/// Each call of a probe in the file that is outside every closure given to
/// `event_wait.until`, at the line of the probe. A probe of `process.self()` or
/// of a `mailbox_support.settled` process is left out.
fn probe_breaches(file: SourceFile) -> List(Breach) {
  let module = syntax.parse(file)
  let calls = syntax.calls(module)
  let waits = waiting_closures(module, calls)
  let exempt = probes_of_settled_state(module, calls)
  list.flat_map(probes, fn(probe) {
    let #(from, named) = probe
    syntax.references_to(module:, from: [from], named:)
  })
  |> list.map(syntax.location_of)
  |> list.filter(fn(location) {
    !list.any(waits, contains(_, location)) && !list.contains(exempt, location)
  })
  |> list.map(fn(location) {
    Breach(
      path: file.path,
      line: syntax.line_of(file.text, location.start),
      rule: "a probe of an eventual state outside a closure given to `event_wait.until`",
    )
  })
  |> list.sort(fn(first, second) { int.compare(first.line, second.line) })
}

/// The span of each closure that is an argument of a call of `event_wait.until`.
fn waiting_closures(
  module: glance.Module,
  calls: List(syntax.Call),
) -> List(glance.Span) {
  let until_locations =
    syntax.references_to(module:, from: ["support/event_wait"], named: ["until"])
    |> list.map(syntax.location_of)
  list.flat_map(calls, fn(call) {
    case list.contains(until_locations, call.function) {
      True -> closures(call.arguments)
      False -> []
    }
  })
}

/// Where the function of each call is written whose first argument is a call of
/// `process.self` or of `mailbox_support.settled`.
fn probes_of_settled_state(
  module: glance.Module,
  calls: List(syntax.Call),
) -> List(glance.Span) {
  let settled_locations =
    list.append(
      syntax.references_to(module:, from: ["support/mailbox_support"], named: [
        "settled",
      ]),
      syntax.references_to(module:, from: ["gleam/erlang/process"], named: [
        "self",
      ]),
    )
    |> list.map(syntax.location_of)
  list.filter_map(calls, fn(call) {
    case call.arguments {
      [first, ..] ->
        case called_function(first) {
          Some(function) ->
            case list.contains(settled_locations, function) {
              True -> Ok(call.function)
              False -> Error(Nil)
            }
          None -> Error(Nil)
        }
      [] -> Error(Nil)
    }
  })
}

/// Where the function is written when the argument is a call.
fn called_function(
  argument: glance.Field(glance.Expression),
) -> Option(glance.Span) {
  case argument {
    glance.LabelledField(item: glance.Call(function:, ..), ..)
    | glance.UnlabelledField(glance.Call(function:, ..)) ->
      Some(syntax.span_of(function))
    glance.LabelledField(..)
    | glance.UnlabelledField(..)
    | glance.ShorthandField(..) -> None
  }
}

fn closures(
  arguments: List(glance.Field(glance.Expression)),
) -> List(glance.Span) {
  list.filter_map(arguments, fn(argument) {
    case argument {
      glance.LabelledField(item: glance.Fn(location:, ..), ..)
      | glance.UnlabelledField(glance.Fn(location:, ..)) -> Ok(location)
      glance.LabelledField(..)
      | glance.UnlabelledField(..)
      | glance.ShorthandField(..) -> Error(Nil)
    }
  })
}

fn contains(outer: glance.Span, inner: glance.Span) -> Bool {
  outer.start <= inner.start && inner.end <= outer.end
}

// ── The test body ───────────────────────────────────────────────────────────

/// Each public test function in the file whose body does not start inside the helper.
fn test_body_breaches(file: SourceFile) -> List(Breach) {
  syntax.parse(file).functions
  |> list.sort(fn(first, second) {
    int.compare(
      first.definition.location.start,
      second.definition.location.start,
    )
  })
  |> list.filter(fn(definition) {
    let function = definition.definition
    function.publicity == glance.Public
    && string.ends_with(function.name, "_test")
    && !starts_inside_the_helper(function.body)
  })
  |> list.map(fn(definition) {
    Breach(
      path: file.path,
      line: syntax.line_of(file.text, definition.definition.location.start),
      rule: "a test body that does not start with `use <- owned_test.run(`",
    )
  })
}

fn starts_inside_the_helper(body: List(glance.Statement)) -> Bool {
  case body {
    [
      glance.Use(
        patterns: [],
        function: glance.Call(
          function: glance.FieldAccess(
            container: glance.Variable(name: "owned_test", ..),
            label: "run",
            ..,
          ),
          ..,
        ),
        ..,
      ),
      ..
    ] -> True
    [glance.Use(..), ..]
    | [glance.Assignment(..), ..]
    | [glance.Assert(..), ..]
    | [glance.Expression(_), ..]
    | [] -> False
  }
}

// ── The deadline limit ──────────────────────────────────────────────────────

/// A test that may run over 20 s alone (60 s in world-data, `slow_milliseconds` in `check`): a row
/// of its part in `check`'s table of part limits names it, so it is not run again alone, and it may ask for a deadline up to that row's number.
pub type LongTest {
  LongTest(
    path: String,
    function: String,
    part: String,
    measured_ms: Int,
    reason: String,
  )
}

/// One row of `check`'s table of part limits: the part, the milliseconds its tests may take and
/// the tests it names.
pub type PartLimit {
  PartLimit(part: String, limit_ms: Int, tests: List(String))
}

/// The tests that may run over 20 s alone (60 s in world-data), each with its longest measured time
/// (on CI where the reason names a run, else alone on the development Mac). The world-data tests
/// that passed under the part's earlier limit of 150 s have no time of their own reported, so 150 s
/// is their bound.
pub fn long_tests() -> List(LongTest) {
  [
    LongTest(
      "test/root/game_wire_quest_test.gleam",
      "six_exile_bots_on_fresh_servers_match_the_baseline_and_the_medic_reaches_the_landing_test",
      "bot-measure-exile",
      399_000,
      "six Exile bots on fresh servers one after the other, the part's whole job; the part's time in run 49694548436 (its six rows added up to 385.8 s)",
    ),
    LongTest(
      "test/root/game_wire_quest_test.gleam",
      "six_dominion_bots_on_fresh_servers_match_the_baseline_and_the_medic_reaches_the_landing_test",
      "bot-measure-dominion",
      353_000,
      "six Dominion bots on fresh servers one after the other, the part's whole job; the part's time in run 49694548436 (its six rows added up to 340.3 s)",
    ),
    LongTest(
      "test/root/vendor_sweep_gate_part_test.gleam",
      "gate_part_runs_on_fresh_databases_test",
      "vendor-sweep",
      200_000,
      "the vendor gate on fresh databases, the part's whole job: 204 s for its 20 vendors on a loaded development Mac",
    ),
    LongTest(
      "test/root/quest_walk_fights_test.gleam",
      "the_walker_gets_past_the_creatures_that_stopped_it_test",
      "quest-walk",
      195_000,
      "the walk of five quests against the server's creatures, their routes and the real ground, on a whole server: 195 s on CI (run 51174049966)",
    ),
    LongTest(
      "test/root/quest_walk_retail_test.gleam",
      "the_walker_completes_a_quest_given_by_a_retail_stand_test",
      "quest-walk",
      90_000,
      "the walk of one quest on a whole server after the retail giver import, which only a machine with the retail record runs: over 60 s alone on a loaded development Mac",
    ),
    LongTest(
      "test/root/route_bot_fights_test.gleam",
      "the_route_bot_kills_every_unit_that_strikes_it_at_level_46_test",
      "quest-walk",
      36_300,
      "boots the whole server and plays a whole fight of level 46: 20.1 s alone on CI (run 53185423328), 36.3 s on a loaded development Mac",
    ),
    LongTest(
      "test/tools/fixture_tables_test.gleam",
      "the_committed_files_are_what_the_generator_makes_from_the_client_test",
      "client-suite",
      190_000,
      "the generator reads the client for every table, the part's whole job (run 49592353055)",
    ),
    LongTest(
      "test/data/table/world_data_counts_test.gleam",
      "no_started_trainer_fights_on_sight_test",
      "world-data",
      150_000,
      "loads the world content on a cold run: passed under 150 s (run 49608692889)",
    ),
    LongTest(
      "test/data/table/receiver_class_tables_test.gleam",
      "the_coverage_run_lists_the_receiver_gaps_with_their_counts_test",
      "world-data",
      150_000,
      "loads the world content on a cold run: passed under 150 s (run 49608692889)",
    ),
    LongTest(
      "test/data/table/collect_source_tables_test.gleam",
      "the_coverage_measure_lists_what_the_placement_does_for_each_linked_collect_objective_test",
      "world-data",
      74_000,
      "loads the world content on a cold run: 73.9 s on CI (run 49650860675); it moves to a pure test with the other world-data files",
    ),
    LongTest(
      "test/tools/coverage_test.gleam",
      "the_coverage_run_states_no_service_link_leave_outs_and_names_the_portal_test",
      "world-data",
      61_500,
      "loads the world content on a cold run: 61.4 s on CI (run 49659349226); it moves to a pure test with the other world-data files",
    ),
    LongTest(
      "test/data/table/world_data_counts_test.gleam",
      "every_bind_place_names_a_world_row_test",
      "world-data",
      61_500,
      "imports the world database's spawns and builds the content tables on a cold run: 61.4 s on CI (run 49663773325); it moves to a pure test with the other world-data files",
    ),
    LongTest(
      "test/shared/creature/spawn_summon_test.gleam",
      "every_creature2_row_summons_the_same_after_the_drop_test",
      "world-data",
      88_000,
      "a whole-table sweep of every Creature2 row, not a measure: 88 s on CI in the real-tables part (run 49593137589), where the whole-table rule refuses a load, so it runs after whole_data.sweep in the nightly world-data run",
    ),
    LongTest(
      "test/root/creature_ground_path_real_test.gleam",
      "over_retail_non_routed_spawns_55_unit_chords_at_six_angles_stay_within_two_test",
      "world-data",
      70_200,
      "walks six chords from every retail creature with no route over the real ground: 70.2 s on CI (run 51032599666)",
    ),
    LongTest(
      "test/shared/creature/creature_attack_test.gleam",
      "every_spell_whose_target_row_masks_no_state_passes_the_target_check_test",
      "world-data",
      73_900,
      "a whole-table sweep of every spell: 73.9 s on CI (run 51032599666)",
    ),
    LongTest(
      "test/shared/creature/creature_route_data_test.gleam",
      "the_bound_contains_the_sampled_walk_test",
      "world-data",
      125_000,
      "samples the walk of every stored route: 124.9 s on CI (run 51032599666)",
    ),
    LongTest(
      "test/root/spell_sweep_wire_test.gleam",
      "every_remaining_caster_no_target_line_has_a_reason_or_a_gap_test",
      "world-data",
      103_600,
      "makes the spell sweep from 12 m of every class and tier for itself: the build took 103.6 s on the development Mac; CI's time is not measured",
    ),
    LongTest(
      "test/data/table/world_data_counts_test.gleam",
      "the_whole_world_database_starts_the_decoded_number_of_spawns_in_each_world_test",
      "spawn-counts",
      29_000,
      "the same test in a run of its own, which loads the world, so it keeps the world-data part's limit: 29.0 s alone on the development Mac with the shared builds taken off; CI's time is not measured",
    ),
    LongTest(
      "test/priv/zone_places_test.gleam",
      "every_place_loads_beside_the_world_database_test",
      "spawn-counts",
      34_700,
      "loads every place beside the world database, as the play server does: 34.7 s alone and 22.9 s in its run, on the development Mac at a load of 24; CI's time is not measured",
    ),
    LongTest(
      "test/root/real_start_test.gleam",
      "the_real_server_boots_and_a_bot_plays_the_opening_test",
      "real-process",
      39_300,
      "boots the whole server and plays the opening: 39.3 and 36.6 s on CI (runs 51516607036 and 51522619033), 34.0 s alone on the development Mac",
    ),
    LongTest(
      "test/root/real_start_test.gleam",
      "the_real_server_with_a_record_directory_writes_health_reports_that_count_through_its_registered_handler_test",
      "real-process",
      38_100,
      "boots the whole server with a record directory: 38.1 and 33.5 s on CI (runs 51516607036 and 51522619033), 30.8 s alone on the development Mac",
    ),
    LongTest(
      "test/scripts/workflow/play_service/play_service_state_test.gleam",
      "state_sh_only_reads_test",
      "real-process",
      20_300,
      "runs the state script once for each case: 20.3 and 20.2 s alone on the development Mac; the part passes on CI",
    ),
    LongTest(
      "test/scripts/workflow/soak/soak_launcher_test.gleam",
      "the_soak_launcher_decides_each_start_and_stop_case_test",
      "real-process",
      20_100,
      "runs the soak launcher once for each case: 20.1 s alone on the development Mac; the part passes on CI",
    ),
  ]
}

/// The rows of `check`'s table of part limits (`part_limits`: part, milliseconds, the tests'
/// names separated by commas, and the reason).
pub fn part_limits(check_text check_text: String) -> List(PartLimit) {
  let assert Ok(#(_, after)) = string.split_once(check_text, "\npart_limits='")
    as "check holds its table of part limits"
  let assert Ok(#(rows, _)) = string.split_once(after, "'")
    as "the table of part limits ends with a quote"
  list.map(string.split(rows, "\n"), fn(row) {
    let assert [part, milliseconds, tests, ..] = string.split(row, " ")
    let assert Ok(limit_ms) = int.parse(milliseconds)
      as "a part limit is a number of milliseconds"
    PartLimit(part:, limit_ms:, tests: string.split(tests, ","))
  })
}

/// The row over the real tree: the runner's limit, the listed tests and `check`'s part limits.
pub fn deadline_limit() -> Rule {
  DeadlineLimit(
    limit_ms: owned_test.runner_limit_ms,
    long: long_tests(),
    part_limits: part_limits(check_text: source.read("check")),
  )
}

/// Each call of `owned_test.run` whose deadline is a literal over the limit, unless its test is
/// in `long` and the deadline is not over its part's limit.
fn deadline_breaches(
  file: SourceFile,
  limit_ms: Int,
  long: List(LongTest),
  part_limits: List(PartLimit),
) -> List(Breach) {
  let module = syntax.parse(file)
  let functions = syntax.function_starts(module)
  let deadline_breaches =
    syntax.calls(module)
    |> list.filter_map(fn(call) {
      case call.called {
        syntax.CalledThroughVariable(variable: "owned_test", label: "run") ->
          case
            syntax.argument(
              arguments: call.arguments,
              label: "timeout_ms",
              position: syntax.FirstArgument,
            )
          {
            Some(glance.Int(value:, ..)) ->
              case int.parse(string.replace(value, "_", "")) {
                Ok(deadline) if deadline > limit_ms -> {
                  let function =
                    syntax.enclosing(functions:, offset: call.function.start)
                  let allowed_up_to =
                    list.find(long, fn(row) {
                      row.path == file.path && row.function == function
                    })
                    |> result.try(fn(row) {
                      list.find(part_limits, fn(entry) {
                        entry.part == row.part
                        && list.contains(entry.tests, row.function)
                      })
                    })
                    |> result.map(fn(entry) { entry.limit_ms })
                    |> result.unwrap(limit_ms)
                  case deadline > allowed_up_to {
                    True ->
                      Ok(Breach(
                        path: file.path,
                        line: syntax.line_of(file.text, call.function.start),
                        rule: "asks for a deadline of "
                          <> int.to_string(deadline)
                          <> " ms, over its limit of "
                          <> int.to_string(allowed_up_to)
                          <> " ms (the runner's, or its part row's for a test in `long_tests`)",
                      ))
                    False -> Error(Nil)
                  }
                }
                Ok(_) | Error(Nil) -> Error(Nil)
              }
            Some(_) | None -> Error(Nil)
          }
        syntax.CalledByName(..)
        | syntax.CalledThroughVariable(..)
        | syntax.CalledThroughField(..)
        | syntax.CalledOtherwise -> Error(Nil)
      }
    })
  list.append(deadline_breaches, listed_test_breaches(file:, module:, long:))
  |> list.sort(fn(a, b) { int.compare(a.line, b.line) })
}

/// The tag a part's tests carry (`check` runs a part's tag alone): the part's name with `_` for
/// `-`, except client-suite, whose tests are tagged client_rows, and spawn-counts, which runs
/// tests of the world-data part by name.
pub fn part_tag(part part: String) -> String {
  case part {
    "client-suite" -> "client_rows"
    "spawn-counts" -> "world_data"
    _ -> string.replace(part, "-", "_")
  }
}

/// A test of `long` in this file that is not there, or that does not carry its part's tag: its
/// part's run would not hold it, and the run would end it at the runner's limit.
fn listed_test_breaches(
  file file: SourceFile,
  module module: glance.Module,
  long long: List(LongTest),
) -> List(Breach) {
  list.filter(long, fn(row) { row.path == file.path })
  |> list.filter_map(fn(row) {
    case
      list.find(module.functions, fn(f) { f.definition.name == row.function })
    {
      Error(Nil) ->
        Ok(Breach(
          path: file.path,
          line: 1,
          rule: row.function
            <> " is listed in `long_tests` and is not a function of this file",
        ))
      Ok(definition) ->
        case
          list.flat_map(definition.definition.body, syntax.tags_of)
          |> list.contains(part_tag(part: row.part))
        {
          True -> Error(Nil)
          False ->
            Ok(Breach(
              path: file.path,
              line: syntax.line_of(
                file.text,
                definition.definition.location.start,
              ),
              rule: row.function
                <> " is listed in `long_tests` for the part "
                <> row.part
                <> " and does not carry its tag `"
                <> part_tag(part: row.part)
                <> "`, so the part's run would not hold it",
            ))
        }
    }
  })
}

// ── The pong barrier ────────────────────────────────────────────────────────
//
// A pong proves only that the connection took what the test sent, not that another
// process's news has arrived, and a test that treated it as proof failed at random when
// that news took one more hop (`game_wire_support.read_settled` waits for it). The list
// holds the functions not yet moved, and can only shrink: one `module function` row per
// function that holds the read, sorted, once each; the row of a function that reads no
// pong is a breach; `most_rows` is the list's length, exactly. The exempt:
// `game_wire_support`'s `read_settled`, which is made of pongs, and the module
// `game_wire_settled_test`, which shows what a pong read misses. A row for a helper that
// tests call covers every test that calls it. `game_client.read_until`, which names its
// frame, and the pongs the bots in `dev` read inside themselves are not read.

/// A function on the list: its module (as `syntax.module_name` writes it), its name, and its
/// row's line of the list file (from 1).
pub type Listed {
  Listed(module: String, function: String, line: Int)
}

/// The list of functions that may still read a pong.
pub const list_path = "test/code_rule/pong_barriers.txt"

/// The most rows the list may hold: its length now.
pub const most_rows = 5

/// The module the settled read is tried in, whose pongs show what a pong read misses.
const primitive_module = "root/game_wire_settled_test"

/// The one function of `game_wire_support` that is made of pongs.
const primitive_function = #("support/game_wire_support", "read_settled")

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

/// Each pong read in a test outside the list, each row of the list that
/// no pong read answers, and the faults of the list itself.
fn pong_breaches(
  files files: List(SourceFile),
  listed listed: List(Listed),
  most_rows most_rows: Int,
) -> List(Breach) {
  let reads =
    list.flat_map(files, reads_of)
    |> list.filter(fn(read) {
      #(read.module, read.function) != primitive_function
    })
  let against_list =
    list_file.against_found(
      found: reads,
      rows: listed,
      matches: fn(row, read) {
        row.module == read.module && row.function == read.function
      },
      unlisted: fn(read) {
        Breach(
          path: read.path,
          line: read.line,
          rule: "a pong read in a test: read with `game_wire_support.read_settled`, which waits for the processes that read the clock, or `await_settled` for a named frame",
        )
      },
      gone: fn(row) {
        list_file.breach(
          path: list_path,
          line: row.line,
          name: row.module <> " " <> row.function,
          what: "reads no pong: take its row off the list",
        )
      },
    )
  list.append(against_list, list_breaches(listed:, most_rows:))
}

/// Every pong read of the file when it is a test module, in the order written.
fn reads_of(file: SourceFile) -> List(Read) {
  let module_name = syntax.module_name(file.path)
  let read_here =
    string.starts_with(file.path, "test/") && module_name != primitive_module
  case read_here {
    False -> []
    True -> {
      let module = syntax.parse(file)
      let functions = syntax.function_starts(module)
      let starts =
        syntax.references_to(
          module:,
          from: ["bots/game_client"],
          named: pong_reads,
        )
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

/// A breach at the last row when the list holds more or fewer than `most_rows`, and one at
/// each row that is not after the row before it.
fn list_breaches(
  listed listed: List(Listed),
  most_rows most_rows: Int,
) -> List(Breach) {
  let too_many =
    list_file.past_the_most(
      rows: listed,
      most_rows:,
      path: list_path,
      line: fn(row) { row.line },
      name: fn(row) { row.module <> " " <> row.function },
      what: "is past the "
        <> int.to_string(most_rows)
        <> " rows the list may hold: move the function onto the settled read instead of listing it",
    )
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
  let too_few =
    list_file.under_the_most(
      rows: listed,
      most_rows:,
      path: list_path,
      line: fn(row) { row.line },
      name: fn(row) { row.module <> " " <> row.function },
      what: "is the last of "
        <> int.to_string(list.length(listed))
        <> " rows, under the "
        <> int.to_string(most_rows)
        <> " the list may hold: lower `most_rows` to "
        <> int.to_string(list.length(listed))
        <> ", so a gone row is no slack for a new function",
    )
  list.flatten([too_many, too_few, disordered])
}

// ── The receive bound ───────────────────────────────────────────────────────
//
// A look at a mailbox that does not wait passes or fails by whether the message has come,
// which no test may leave to timing. A test looks only through `support/already_there`,
// whose every call states why the message is there (`because`), and takes no other zero
// bound. Read in every Gleam file under `test/` (the files `RealClock` lists too) and every
// Erlang file:
// - a reference to `process.receive` or `process.selector_receive` is allowed only as the
//   function of a call (a capture too) whose `within` is a positive integer literal, or a
//   constant of the same module holding one; a bound of 0, a variable, a constant of
//   another module, and the function passed on as a value are refused. The one module
//   that takes a bound of 0 is `already_there`.
// - a reference to a function of `already_there` is allowed only as the function of a
//   call whose `because` is a string written in the call, not blank; the helper's own
//   functions pass their reason on freely.
// - a test Erlang file's `receive ... after 0` is refused, found as `timed_receive_lines`
//   finds a timeout, so a comment, a string and a `try`'s `after` are not one.
// A function in `receive_exceptions` may make one look of its own kind, with its reason.
//
// The rule reads names, not scopes: an unqualified `receive` that a parameter or a local
// shadows is read as the import, a refusal, which is the safe side. The other way it
// lets one through: a module constant's name that a `let` or parameter rebinds to 0 is
// still read as the constant. Not refused either: an Erlang `after (0)` or `after ?MACRO`,
// a bound written in hex, octal or binary (refused as not a plain literal), and an
// external that calls the select function directly.

/// The module whose functions look at a mailbox without waiting, as a path and as an
/// import.
const look_path = "test/support/already_there.gleam"

const look_module = "support/already_there"

/// The functions of that module that take a `because`.
const look_functions = ["look", "look_selected", "message", "nothing", "drained"]

/// A refused place: its line, the function that holds it and what is wrong.
type Refused {
  Refused(line: Int, function: String, rule: String)
}

/// Each place of the file the receive-bound row refuses, outside the functions of
/// `exceptions`, each of which excuses the first place it holds.
fn receive_bound_breaches(
  file: SourceFile,
  exceptions: List(BoundException),
) -> List(Breach) {
  let found = case string.ends_with(file.path, ".erl") {
    True -> zero_receives_refused(file)
    False -> receives_refused(file)
  }
  list.fold(exceptions, found, fn(left, exception) {
    case exception.path == file.path {
      True -> without_first(left, in: exception.function)
      False -> left
    }
  })
  |> list.map(fn(refused) {
    Breach(path: file.path, line: refused.line, rule: refused.rule)
  })
}

fn without_first(refused: List(Refused), in function: String) -> List(Refused) {
  case refused {
    [] -> []
    [first, ..rest] ->
      case first.function == function {
        True -> rest
        False -> [first, ..without_first(rest, in: function)]
      }
  }
}

fn zero_receives_refused(file: SourceFile) -> List(Refused) {
  list.map(erlang_calls.zero_receives(file.text), fn(found) {
    Refused(
      line: found.0,
      function: found.1,
      rule: "a receive with `after 0` looks at a mailbox without waiting: wait for the message, or say why it is there",
    )
  })
}

fn receives_refused(file: SourceFile) -> List(Refused) {
  let module = syntax.parse(file)
  let functions = syntax.function_starts(module)
  let calls = syntax.calls(module)
  let in_look_module = file.path == look_path
  let receives =
    syntax.references_to(
      module:,
      from: ["gleam/erlang/process"],
      named: bounded_receives,
    )
    |> list.filter_map(fn(reference) {
      let location = syntax.location_of(reference)
      case list.find(calls, fn(call) { call.function == location }) {
        Error(Nil) ->
          Ok(#(
            location.start,
            "a receive passed on as a value: its bound cannot be read",
          ))
        Ok(call) ->
          result.map(bound_refused(call:, module:, in_look_module:), fn(rule) {
            #(location.start, rule)
          })
      }
    })
  let reasons = case in_look_module {
    True -> []
    False ->
      syntax.references_to(module:, from: [look_module], named: look_functions)
      |> list.filter_map(fn(reference) {
        let location = syntax.location_of(reference)
        case list.find(calls, fn(call) { call.function == location }) {
          Error(Nil) ->
            Ok(#(
              location.start,
              "a function of already_there passed on as a value: its reason cannot be read",
            ))
          Ok(call) ->
            result.map(reason_refused(call), fn(rule) {
              #(location.start, rule)
            })
        }
      })
  }
  list.append(receives, reasons)
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  |> list.map(fn(found) {
    Refused(
      line: syntax.line_of(file.text, found.0),
      function: syntax.enclosing(functions:, offset: found.0),
      rule: found.1,
    )
  })
}

/// Why a call of `process.receive` or `selector_receive` is refused, or `Error(Nil)`
/// when its bound is allowed.
fn bound_refused(
  call call: syntax.Call,
  module module: glance.Module,
  in_look_module in_look_module: Bool,
) -> Result(String, Nil) {
  let wrong =
    "a receive whose bound is not a positive literal or a constant of this module holding one"
  case
    syntax.argument(
      arguments: call.arguments,
      label: "within",
      position: syntax.LastArgument,
    )
  {
    Some(glance.Int(value:, ..)) ->
      case integer_of(value) {
        Ok(0) if in_look_module -> Error(Nil)
        Ok(0) ->
          Ok(
            "a receive at 0 looks at a mailbox without waiting: use `already_there` and say why the message is there",
          )
        Ok(bound) if bound > 0 -> Error(Nil)
        Ok(_) | Error(Nil) -> Ok(wrong)
      }
    Some(glance.Variable(name:, ..)) ->
      case list.contains(positive_constants(module), name) {
        True -> Error(Nil)
        False -> Ok(wrong)
      }
    Some(_) | None -> Ok(wrong)
  }
}

/// The names of the module's constants whose value is a positive integer literal.
fn positive_constants(module: glance.Module) -> List(String) {
  list.filter_map(module.constants, fn(definition) {
    case definition.definition.value {
      glance.Int(value:, ..) ->
        case integer_of(value) {
          Ok(bound) if bound > 0 -> Ok(definition.definition.name)
          Ok(_) | Error(Nil) -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

fn integer_of(value: String) -> Result(Int, Nil) {
  int.parse(string.replace(value, "_", ""))
}

/// Why a call of a function of `already_there` is refused, or `Error(Nil)` when its
/// `because` is a string written in the call that is not blank.
fn reason_refused(call: syntax.Call) -> Result(String, Nil) {
  case
    syntax.argument(
      arguments: call.arguments,
      label: "because",
      position: syntax.LastArgument,
    )
  {
    Some(glance.String(value:, ..)) ->
      case string.trim(value) {
        "" -> Ok("a look at a mailbox whose `because` is blank")
        _ -> Error(Nil)
      }
    Some(_) | None ->
      Ok(
        "a look at a mailbox whose `because` is not a string written in the call",
      )
  }
}
