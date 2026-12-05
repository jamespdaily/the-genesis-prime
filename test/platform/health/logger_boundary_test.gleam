//// The boundary between the health handler and Erlang's logger: `health.install` against the
//// real logger, and every change of the logger's settings that stops or alters the count. The
//// logger's primary level, filters, module levels and handlers are the node's and shared by
//// every test, so the tests that change them are `serial`, and each puts back what it found
//// even when it fails (`health_logger_support.hold_logger`). The dashboard is a development
//// tool, so the client has no say: the evidence is OTP's logger and the measurements on issue
//// 1805 (comment "Design"), named in each test.

import genesis_prime/platform/health/coverage
import genesis_prime/platform/health/health.{type Counters}
import genesis_prime/platform/health/report.{Counts, Report}
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/already_there
import support/health_logger_support.{
  AnonymousFunction, OtherArguments, OtherFunction,
}
import support/health_support.{type Rig}
import support/recording_support
import tools/log_capture
import tools/owned_test
import unitest

// ── The install ─────────────────────────────────────────────────────────────

/// Source: the design's "Handler install and coverage" (the measured config shape: the handler's
/// module and `config` map with the counters); OTP's logger levels: a handler's callback sees
/// every event the primary level lets through, so the info lines reach it and only the callback
/// leaves them uncounted. The report that follows is taken after a baseline, so a line another
/// test logged in the window between the install and the test's domain filter cannot move the
/// numbers.
pub fn install_registers_one_handler_with_this_modules_callback_and_this_runs_counters_and_warning_error_and_critical_lines_reach_the_next_report_and_info_lines_do_not_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("serial")
  let held = health_logger_support.hold_logger()
  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:) |> health_support.with_handler
    let handler = rig.names.handler
    assert health_logger_support.handler_config(handler, rig.counters)
      == #(coverage.handler_module, True)
      as "the handler is this module's callback and holds the run's counters"
    assert health_logger_support.listed_times(handler) == 1
      as "the handler is listed once"

    let lines = process.new_subject()
    let capture = log_capture.start_all(into: lines)
    let marker =
      "health_test_info_" <> int.to_string(recording_support.unique_number())
    log_capture.at_level(level: atom.create("info"), body: fn() {
      health_support.feed(rig, health_support.reading(active: 10, total: 100))
      let #(_status, sampler) = health_support.start(rig)
      let assert Some(Report(log: Some(before), ..)) =
        health_support.latest(rig)
        as "the baseline report counts"
      let say = fn(level, times) {
        list.each(list.repeat(Nil, times), fn(_) {
          health_logger_support.log_in_domain(
            level,
            rig.names.domain,
            marker <> " " <> level,
          )
        })
      }
      say("info", 2)
      say("warning", 3)
      say("error", 1)
      say("critical", 1)
      let _sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 20, total: 200),
        )
      let assert Some(Report(log: Some(after), ..)) = health_support.latest(rig)
        as "the next report counts"
      assert after
        == Counts(
          warning: before.warning + 3,
          error: before.error + 1,
          critical_or_worse: before.critical_or_worse + 1,
        )
        as "three warnings, one error and one critical line are counted, the info lines are not"
    })
    let delivered =
      already_there.drained(
        from: lines,
        because: "the logger runs the capture's callback in the logging process, which sent each line before its call returned",
      )
      |> list.filter(fn(line) {
        let #(level, text, _metadata) = line
        level == "info" && string.contains(text, marker)
      })
    assert list.length(delivered) == 2
      as "the two info lines passed the primary level, so only the callback left them uncounted"
    log_capture.stop(capture)
  })
  health_logger_support.release_logger(held)
}

/// Source: measured on issue 1805 (`logger:add_handler` with a held id gives
/// `{error, {already_exist, Id}}` and the first config stays); `show_info_lines` and
/// `keep_mailboxes_out_of_crash_reports` make the same infinite-timeout logger call first
/// (`genesis_prime_step_runtime_ffi.erl:13-17,27-28`; OTP `logger_server.erl:378-387`), so a
/// logger that is blocked or gone at install adds no class of its own. It changes no level or
/// filter, so it is not `serial`.
pub fn install_with_the_id_held_by_another_handler_logs_one_warning_returns_and_keeps_the_first_handler_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:)
    let handler = rig.names.handler
    let foreign = health.new_counters()
    let logged = process.new_subject()
    let capture = log_capture.start(from: process.self(), into: logged)
    health_logger_support.add_handler(
      handler,
      atom.create("log_capture_ffi"),
      foreign,
      rig.names.domain,
    )
    health_logger_support.remove_handler_when_owner_ends(handler)

    health.install(rig.settings)

    let assert [#("warning", text)] =
      already_there.drained(
        from: logged,
        because: "install logs in this process before it returns",
      )
      as "install logs exactly one warning"
    assert string.contains(text, atom.to_string(handler))
      as "the warning names the handler id"
    assert health_logger_support.handler_config(handler, foreign)
      == #("log_capture_ffi", True)
      as "the first handler's config is unchanged"
    assert health_logger_support.listed_times(handler) == 1
      as "the id is listed once"

    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(_status, _sampler) = health_support.start(rig)
    let assert Some(Report(log:, ..)) = health_support.latest(rig)
      as "a sampler on these counters writes"
    assert log == None
      as "its report has no log counts: the handler is not ours"
    log_capture.stop(capture)
  })
}

// ── Changes that stop or alter the count ────────────────────────────────────

/// One change of the logger's settings the log field cannot vouch for.
type Change {
  HandlerRemoved
  HandlerWithOtherCounters
  HandlerOfAnotherModule
  HandlerLevelRaised
  SecondHandlerFilter
  KnownHandlerFilterWithOtherFunction
  KnownHandlerFilterAsAnonymousFun
  KnownHandlerFilterWithOtherArguments
  PrimaryLevelRaised
  KnownPrimaryFilterWithOtherFunction
  KnownPrimaryFilterWithOtherArguments
  ModuleLevelSet
}

/// The names one row makes up for itself.
type Names {
  Names(
    /// A handler filter id the rule does not know, and the domain of a filter's other arguments
    /// (the probe's own is `never`, so these differ).
    extra: Atom,
    /// The id of the test's own primary filter, which the rule knows.
    probe: Atom,
    /// A domain no event carries.
    never: Atom,
    /// The primary level before the row.
    level: Atom,
    /// Counters of another run.
    other: Counters,
  )
}

fn row_names() -> Names {
  let number = int.to_string(recording_support.unique_number())
  Names(
    extra: atom.create("health_test_extra_" <> number),
    probe: atom.create("health_test_probe_" <> number),
    never: atom.create("health_test_never_" <> number),
    level: log_capture.primary_level(),
    other: health.new_counters(),
  )
}

fn our_module() -> Atom {
  atom.create(coverage.handler_module)
}

/// The handler as `install` adds it, again, after a foreign one was removed.
fn handler_put_back(rig: Rig) -> Nil {
  health_logger_support.remove_handler(rig.names.handler)
  health_logger_support.add_handler(
    rig.names.handler,
    our_module(),
    rig.counters,
    rig.names.domain,
  )
}

fn change(what: Change, rig: Rig, names: Names) -> Nil {
  let handler = rig.names.handler
  let domain = rig.names.domain
  case what {
    HandlerRemoved -> health_logger_support.remove_handler(handler)
    HandlerWithOtherCounters -> {
      health_logger_support.remove_handler(handler)
      health_logger_support.add_handler(
        handler,
        our_module(),
        names.other,
        domain,
      )
    }
    HandlerOfAnotherModule -> {
      health_logger_support.remove_handler(handler)
      health_logger_support.add_handler(
        handler,
        atom.create("log_capture_ffi"),
        rig.counters,
        domain,
      )
    }
    HandlerLevelRaised ->
      health_logger_support.set_handler_level(handler, "error")
    SecondHandlerFilter ->
      health_logger_support.add_handler_filter(handler, names.extra, domain)
    KnownHandlerFilterWithOtherFunction ->
      health_logger_support.replace_handler_filter(
        handler,
        OtherFunction,
        domain,
        names.never,
      )
    KnownHandlerFilterAsAnonymousFun ->
      health_logger_support.replace_handler_filter(
        handler,
        AnonymousFunction,
        domain,
        names.never,
      )
    KnownHandlerFilterWithOtherArguments ->
      health_logger_support.replace_handler_filter(
        handler,
        OtherArguments,
        domain,
        names.never,
      )
    PrimaryLevelRaised -> log_capture.set_primary_level(atom.create("error"))
    KnownPrimaryFilterWithOtherFunction ->
      health_logger_support.replace_primary_filter(
        names.probe,
        OtherFunction,
        names.never,
      )
    KnownPrimaryFilterWithOtherArguments ->
      health_logger_support.replace_primary_filter(
        names.probe,
        OtherArguments,
        names.extra,
      )
    ModuleLevelSet ->
      health_logger_support.set_module_level(module_of_the_row())
  }
}

fn put_back(what: Change, rig: Rig, names: Names) -> Nil {
  let handler = rig.names.handler
  let domain = rig.names.domain
  case what {
    HandlerRemoved | HandlerWithOtherCounters | HandlerOfAnotherModule ->
      handler_put_back(rig)
    HandlerLevelRaised ->
      health_logger_support.set_handler_level(handler, "all")
    SecondHandlerFilter ->
      health_logger_support.remove_handler_filter(handler, names.extra)
    KnownHandlerFilterWithOtherFunction
    | KnownHandlerFilterAsAnonymousFun
    | KnownHandlerFilterWithOtherArguments ->
      health_logger_support.restore_domain_filter(handler, domain)
    PrimaryLevelRaised -> log_capture.set_primary_level(names.level)
    KnownPrimaryFilterWithOtherFunction
    | KnownPrimaryFilterWithOtherArguments -> {
      health_logger_support.remove_primary_filter(names.probe)
      health_logger_support.add_primary_probe(names.probe, names.never)
    }
    ModuleLevelSet ->
      health_logger_support.unset_module_level(module_of_the_row())
  }
}

/// The module whose level the row sets: one no other test logs from.
fn module_of_the_row() -> Atom {
  atom.create("health_logger_support_ffi")
}

/// Source: the design's "Handler install and coverage" and its eight conditions; measured on
/// issue 1805 (a handler added again with the same counters got 1 delivery, with other counters
/// 0, and `=:=` on the counters is false; a handler filter replaced under its id by another
/// function or other arguments reads back changed; an anonymous fun reads back with a generated
/// name, `-main/1-fun-3-`); OTP `logger_backend.erl:103-111`. Each row builds its own counters,
/// handler id and sampler, so one row's latch does not hide the next. The line in the gap is
/// logged after the first report that must be null, so a callback that a change made raise
/// cannot be the reason it is null.
pub fn a_logger_change_that_stops_or_alters_the_count_makes_the_log_field_null_and_it_stays_null_when_the_change_is_put_back_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let held = health_logger_support.hold_logger()
  let rows = [
    #("the handler is removed", HandlerRemoved),
    #(
      "the same id holds a handler with other counters",
      HandlerWithOtherCounters,
    ),
    #("the same id holds a handler of another module", HandlerOfAnotherModule),
    #("the handler's level is raised to error", HandlerLevelRaised),
    #(
      "a second handler filter is added under an unknown id",
      SecondHandlerFilter,
    ),
    #(
      "a known handler filter's id is re-added with another function",
      KnownHandlerFilterWithOtherFunction,
    ),
    #(
      "a known handler filter's id is re-added as an anonymous fun with the known arguments",
      KnownHandlerFilterAsAnonymousFun,
    ),
    #(
      "a known handler filter's id is re-added with the same function and other arguments",
      KnownHandlerFilterWithOtherArguments,
    ),
    #("the primary level is raised to error", PrimaryLevelRaised),
    #(
      "a known primary filter is re-added with another function",
      KnownPrimaryFilterWithOtherFunction,
    ),
    #(
      "a known primary filter is re-added with other arguments",
      KnownPrimaryFilterWithOtherArguments,
    ),
    #("a module level is set", ModuleLevelSet),
  ]
  list.each(rows, fn(row) {
    let #(name, what) = row
    recording_support.in_folder(fn(folder) {
      let names = row_names()
      let rig = health_support.rig(folder:)
      // A primary filter of the test's own is known to the rule, so it is added first.
      case what {
        KnownPrimaryFilterWithOtherFunction
        | KnownPrimaryFilterWithOtherArguments ->
          health_logger_support.add_primary_probe(names.probe, names.never)
        _ -> Nil
      }
      let rig = health_support.with_handler(rig)
      let gap = fn() {
        health_logger_support.log_in_domain(
          "warning",
          rig.names.domain,
          "a line in the gap",
        )
      }
      let log_of = fn() {
        let assert Some(Report(log:, ..)) = health_support.latest(rig)
          as { name <> ": the file holds one whole report" }
        log
      }

      health_support.feed(rig, health_support.reading(active: 10, total: 100))
      let #(_status, sampler) = health_support.start(rig)
      assert log_of() != None as { name <> ": the control report has counts" }

      change(what, rig, names)
      let sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 20, total: 200),
        )
      assert log_of() == None as { name <> ": the next report has no counts" }

      gap()
      put_back(what, rig, names)
      gap()
      let _sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 30, total: 300),
        )
      assert log_of() == None
        as { name <> ": the counts stay null when the change is put back" }
      Nil
    })
  })
  health_logger_support.release_logger(held)
}
