//// The coverage rule of the health report (`genesis_prime/platform/health/coverage`): the
//// report shows the logger's counts only while the handler has seen every warning since it was
//// installed, and one failed check hides them for the rest of the VM. Evidence for each row:
//// the design on issue 1805 (comment "Design", "Handler install and coverage"), which lists
//// the measured delivery of one event to a counting handler for each stopping setting, and OTP
//// `logger_backend.erl:28-60,88-136`, `logger_config.erl:56-72`.

import genesis_prime/platform/health/coverage.{
  type Filter, type HandlerView, type LoggerView, type PrimaryView, Filter,
  HandlerView, Known, LevelAll, LevelError, LevelInfo, LevelNone, LevelWarning,
  Log, LoggerView, PrimaryView, Stop, Unreadable,
}
import genesis_prime/platform/health/report.{type Counts, Counts}
import gleam/list
import gleam/option.{type Option, None, Some}
import tools/owned_test

/// The parts of a logger view that a row changes one of. `LoggerView` has a second variant,
/// so a row cannot update it directly.
type Parts {
  Parts(
    listed: Bool,
    handler: Option(HandlerView),
    primary: PrimaryView,
    module_levels: Bool,
  )
}

fn view(parts: Parts) -> LoggerView {
  LoggerView(
    listed: parts.listed,
    handler: parts.handler,
    primary: parts.primary,
    module_levels: parts.module_levels,
  )
}

/// The two filters the real server puts on the logger's primary configuration
/// (`genesis_prime_step_runtime_ffi.erl:13-31`; the design's table).
fn progress_filter() -> Filter {
  Filter(
    id: "progress_reports",
    module: "logger_filters",
    name: "progress",
    arity: 2,
    args: "stop",
  )
}

fn mailbox_filter() -> Filter {
  Filter(
    id: "crash_report_mailboxes",
    module: "genesis_prime_step_runtime_ffi",
    name: "without_mailboxes",
    arity: 2,
    args: "no_extra",
  )
}

/// The handler's own filter in a test: a domain filter with its arguments.
fn domain_filter() -> Filter {
  Filter(
    id: "only_here",
    module: "logger_filters",
    name: "domain",
    arity: 2,
    args: "{log,super,[here]}",
  )
}

fn handler() -> HandlerView {
  HandlerView(
    module: coverage.handler_module,
    counters_ours: True,
    level: LevelAll,
    filter_default: Log,
    filters: [],
  )
}

fn primary() -> PrimaryView {
  PrimaryView(level: LevelInfo, filter_default: Log, filters: [
    progress_filter(),
    mailbox_filter(),
  ])
}

/// The complete view: every condition holds.
fn complete() -> Parts {
  Parts(
    listed: True,
    handler: Some(handler()),
    primary: primary(),
    module_levels: False,
  )
}

fn known() -> coverage.Known {
  Known(primary: [progress_filter(), mailbox_filter()], handler: [
    domain_filter(),
  ])
}

fn counts() -> Counts {
  Counts(warning: 3, error: 1, critical_or_worse: 0)
}

fn with_handler(change: fn(HandlerView) -> HandlerView) -> LoggerView {
  view(Parts(..complete(), handler: Some(change(handler()))))
}

fn with_primary(change: fn(PrimaryView) -> PrimaryView) -> LoggerView {
  view(Parts(..complete(), primary: change(primary())))
}

/// One field of a filter changed, for the five fields.
fn filter_variants(filter: Filter) -> List(#(String, Filter)) {
  [
    #("id", Filter(..filter, id: filter.id <> "_other")),
    #("module", Filter(..filter, module: filter.module <> "_other")),
    #("name", Filter(..filter, name: filter.name <> "_other")),
    #("arity", Filter(..filter, arity: filter.arity + 1)),
    #("args", Filter(..filter, args: filter.args <> "_other")),
  ]
}

pub fn the_log_field_is_present_only_when_the_handler_is_listed_and_ours_and_no_level_filter_or_module_level_can_stop_a_warning_and_a_failed_check_latches_test() -> Nil {
  use <- owned_test.run(30_000)
  // Counts shown, the latch stays clear.
  let shown = [
    #("the complete view", view(complete())),
    #(
      "the handler's own known filter",
      with_handler(fn(h) { HandlerView(..h, filters: [domain_filter()]) }),
    ),
    #(
      "primary level all, the boundary",
      with_primary(fn(p) { PrimaryView(..p, level: LevelAll) }),
    ),
    #(
      "primary level warning, the boundary",
      with_primary(fn(p) { PrimaryView(..p, level: LevelWarning) }),
    ),
  ]
  list.each(shown, fn(row) {
    let #(name, logger) = row
    assert coverage.log_field(logger, known(), counts(), False)
      == #(Some(counts()), False)
      as name
  })

  // Counts not shown, the latch set.
  let hidden = [
    #(
      "the id is missing from the handler ids",
      view(Parts(..complete(), listed: False)),
    ),
    #(
      "the handler's config is missing",
      view(Parts(..complete(), handler: None)),
    ),
    #(
      "the handler's module is not ours",
      with_handler(fn(h) { HandlerView(..h, module: "some_other_handler") }),
    ),
    #(
      "the handler's counters are not ours",
      with_handler(fn(h) { HandlerView(..h, counters_ours: False) }),
    ),
    #(
      "handler level error",
      with_handler(fn(h) { HandlerView(..h, level: LevelError) }),
    ),
    #(
      "handler level none",
      with_handler(fn(h) { HandlerView(..h, level: LevelNone) }),
    ),
    #(
      "handler filter_default stop",
      with_handler(fn(h) { HandlerView(..h, filter_default: Stop) }),
    ),
    #(
      "primary level error",
      with_primary(fn(p) { PrimaryView(..p, level: LevelError) }),
    ),
    #(
      "primary level none",
      with_primary(fn(p) { PrimaryView(..p, level: LevelNone) }),
    ),
    #(
      "primary filter_default stop",
      with_primary(fn(p) { PrimaryView(..p, filter_default: Stop) }),
    ),
    #("a module level is set", view(Parts(..complete(), module_levels: True))),
    #("the view is unreadable", Unreadable),
  ]
  list.each(hidden, fn(row) {
    let #(name, logger) = row
    assert coverage.log_field(logger, known(), counts(), False) == #(None, True)
      as name
  })

  // A filter that differs from its known twin in exactly one of its five fields, on the
  // handler side and on the primary side: each must be unknown.
  list.each(filter_variants(domain_filter()), fn(variant) {
    let #(field, filter) = variant
    let logger = with_handler(fn(h) { HandlerView(..h, filters: [filter]) })
    assert coverage.log_field(logger, known(), counts(), False) == #(None, True)
      as { "a handler filter that differs in its " <> field }
  })
  list.each(filter_variants(progress_filter()), fn(variant) {
    let #(field, filter) = variant
    let logger =
      with_primary(fn(p) {
        PrimaryView(..p, filters: [filter, mailbox_filter()])
      })
    assert coverage.log_field(logger, known(), counts(), False) == #(None, True)
      as { "a primary filter that differs in its " <> field }
  })

  // The latch: a complete view after a failure still shows no counts, and the latch stays set.
  assert coverage.log_field(view(complete()), known(), counts(), True)
    == #(None, True)
    as "a complete view when the latch was already set"
}
