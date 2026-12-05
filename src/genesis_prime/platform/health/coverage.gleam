//// Whether the logger's handler has seen every warning since it was installed, from a typed
//// view of the logger that one Erlang read builds, so the rule never sees an Erlang term.

import genesis_prime/platform/health/report.{type Counts}
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}

/// The logger's levels, from the lowest it lets through to the highest, then none.
pub type Level {
  LevelAll
  LevelDebug
  LevelInfo
  LevelNotice
  LevelWarning
  LevelError
  LevelCritical
  LevelAlert
  LevelEmergency
  LevelNone
}

/// What the logger does when no filter decides or when a filter says stop.
pub type Action {
  Log
  Stop
}

/// One filter as the logger holds it: its id, the module, name and arity of its function,
/// and its arguments as one line of text.
pub type Filter {
  Filter(id: String, module: String, name: String, arity: Int, args: String)
}

/// The handler's own entry in the logger.
pub type HandlerView {
  HandlerView(
    module: String,
    counters_ours: Bool,
    level: Level,
    filter_default: Action,
    filters: List(Filter),
  )
}

/// The logger's primary configuration.
pub type PrimaryView {
  PrimaryView(level: Level, filter_default: Action, filters: List(Filter))
}

/// What the logger holds that decides whether the handler sees a warning. `module_levels` is
/// whether any module level is above warning, since a module level replaces the primary level
/// for its module's events and a lower one only lets more through.
pub type LoggerView {
  LoggerView(
    listed: Bool,
    handler: Option(HandlerView),
    primary: PrimaryView,
    module_levels: Bool,
  )
  /// A level or a filter outside what the types hold.
  Unreadable
}

/// The filters the server itself puts on the logger and no warning can pass through unseen.
pub type Known {
  Known(primary: List(Filter), handler: List(Filter))
}

/// The module of the handler's callback, as the logger names it.
pub const handler_module = "genesis_prime_health_ffi"

/// Whether a level lets a warning through.
fn admits_warning(level: Level) -> Bool {
  case level {
    LevelAll | LevelDebug | LevelInfo | LevelNotice | LevelWarning -> True
    LevelError | LevelCritical | LevelAlert | LevelEmergency | LevelNone ->
      False
  }
}

/// Whether every filter is one of the known ones, by all five fields: what a filter does is
/// fixed by its function and its arguments, not by its id.
fn all_known(filters: List(Filter), known: List(Filter)) -> Bool {
  list.all(filters, list.contains(known, _))
}

/// Whether a warning from any process reaches the handler's counters: the handler is listed
/// and ours, no level or module level stops a warning, and every filter is one that cannot
/// stop it (OTP `logger_backend.erl:28-60,88-136`, `logger_config.erl:56-72`).
fn covered(view: LoggerView, known: Known) -> Bool {
  case view {
    Unreadable -> False
    LoggerView(listed:, handler: Some(handler), primary:, module_levels:) ->
      listed
      && !module_levels
      && handler.module == handler_module
      && handler.counters_ours
      && admits_warning(handler.level)
      && handler.filter_default == Log
      && all_known(handler.filters, known.handler)
      && admits_warning(primary.level)
      && primary.filter_default == Log
      && all_known(primary.filters, known.primary)
    LoggerView(handler: None, ..) -> False
  }
}

/// The report's `log` field and the latch after this tick: the counts only while the handler
/// has seen every warning since it was installed. One failed check sets the latch for the rest
/// of the VM, since lines logged while it failed were not counted and nothing says how many.
pub fn log_field(
  view: LoggerView,
  known: Known,
  counts: Counts,
  lost: Bool,
) -> #(Option(Counts), Bool) {
  use <- bool.guard(when: lost || !covered(view, known), return: #(None, True))
  #(Some(counts), False)
}
