//// Whether the logger's handler has seen every warning since it was installed, from a typed
//// view of the logger that one Erlang read builds, so the rule never sees an Erlang term.

import genesis_prime/platform/health/report.{type Counts}
import gleam/option.{type Option, None}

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

/// What the logger holds that decides whether the handler sees a warning.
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

/// The report's `log` field and the latch after this tick.
pub fn log_field(
  _view: LoggerView,
  _known: Known,
  _counts: Counts,
  _lost: Bool,
) -> #(Option(Counts), Bool) {
  #(None, False)
}
