//// The play server's health report: what the sampler reads from the runtime, the counters the
//// logger's handler adds to, and the settings the server's tree starts the sampler with.
////
//// The counters have no owner process: every logging process adds to them and one sampler
//// reads them, so they are an OTP `counters` reference that outlives every sampler (the one
//// exception to one owner for each piece of state, which Jim approved on 2026-12-05).

import genesis_prime/platform/health/coverage.{
  type Known, type LoggerView, Filter, Known,
}
import genesis_prime/platform/health/report.{type Counts, type Reading}
import genesis_prime/platform/health/tree.{type Key}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Name, type Pid, type Subject}

/// The counters the handler adds to and the sampler reads: warning, error, critical or worse,
/// the report's sequence number, the sampler's generation and the latch `lost`.
pub type Counters

/// The message the sampler sends itself, and a test sends it to drive a tick.
pub type Tick {
  Tick
}

/// What the status supervisor starts the sampler with.
pub type Settings {
  Settings(
    /// The one file the sampler writes.
    file: String,
    counters: Counters,
    /// The time between the end of one write and the next tick.
    period_ms: Int,
    /// Asks for the next `Tick` after `period_ms`: a timer in production, the test's own hand
    /// in a test, since no test names a clock.
    schedule: fn(Subject(Tick), Int) -> Nil,
    /// The scheduler reading: the runtime's in production, the test's own in a test.
    sample: fn() -> Reading,
    /// How often the status supervisor may restart the sampler within `restart_period_s`.
    restart_intensity: Int,
    restart_period_s: Int,
    /// How long the sampler has to stop.
    shutdown_ms: Int,
    /// The logger handler's id.
    handler: Atom,
    /// The filters the server itself puts on the logger.
    known: Known,
    /// The supervisors whose children the sampler counts each tick.
    supervisors: List(Watched),
    /// How long one count call may wait for its supervisor.
    count_bound_ms: Int,
  )
}

/// A supervisor the sampler counts: its report key and how to find its process now. A `Name` is
/// typed by the message of the process it names, so each name's type differs and the list holds
/// the lookup, not the name.
pub type Watched {
  Watched(key: Key, find: fn() -> Result(Pid, Nil))
}

/// The supervisor registered under `name`, watched as `key`.
pub fn watch(key: Key, name: Name(message)) -> Watched {
  Watched(key:, find: fn() { process.named(name) })
}

/// The number of active children the supervisor at `pid` reports, or an error when it gives no
/// answer within `bound_ms` (no process, a supervisor that ends while asked, or one that is
/// stuck: OTP's own `count_children` waits for ever). The caller asks only a factory supervisor.
@external(erlang, "genesis_prime_health_ffi", "children")
pub fn children(pid: Pid, bound_ms bound_ms: Int) -> Result(Int, Nil)

/// A new set of counters, all zero.
@external(erlang, "genesis_prime_health_ffi", "new_counters")
pub fn new_counters() -> Counters

/// The id the production handler is installed under.
@external(erlang, "genesis_prime_health_ffi", "handler_id")
pub fn handler_id() -> Atom

/// The filters the real server puts on the logger, which cannot stop a warning: OTP's progress
/// filter stops progress reports and returns `ignore` for every other event
/// (`logger_filters.erl:197-200`), and `without_mailboxes` returns the event, edited or not
/// (`genesis_prime_step_runtime_ffi.erl:34-40`). `start` adds both
/// (`genesis_prime_step_runtime_ffi.erl:13-31`). A filter is known by its function and its
/// arguments, not by its id, so a renamed `without_mailboxes` is no longer known and the
/// report's `log` is null.
pub fn production_known() -> Known {
  Known(
    primary: [
      Filter(
        id: "progress_reports",
        module: "logger_filters",
        name: "progress",
        arity: 2,
        args: "stop",
      ),
      Filter(
        id: "crash_report_mailboxes",
        module: "genesis_prime_step_runtime_ffi",
        name: "without_mailboxes",
        arity: 2,
        args: "no_extra",
      ),
    ],
    handler: [],
  )
}

/// The runtime's scheduler reading.
@external(erlang, "genesis_prime_health_ffi", "read_schedulers")
pub fn production_sample() -> Reading

/// Asks the timer for a `Tick` to `subject` after `delay_ms`.
pub fn production_schedule(subject: Subject(Tick), delay_ms: Int) -> Nil {
  let _timer = process.send_after(subject, delay_ms, Tick)
  Nil
}

/// Adds the logger handler that counts warning, error and critical lines under
/// `settings.handler`, with `settings.counters`. A refusal is one warning and
/// never fails the start: health is an observation. It runs after the start's two
/// other logger calls, so a logger that is blocked or gone has already stopped
/// the start by then.
pub fn install(settings: Settings) -> Nil {
  case add_handler(settings.handler, settings.counters) {
    Ok(Nil) -> Nil
    Error(reason) ->
      runtime.log(
        step.LogWarning,
        boot_error_text(settings.handler, reason),
        step.no_one,
      )
  }
}

/// Adds the logger handler `id` with this module's callback and `counters` in its config; the
/// refusal is the logger's own term.
@external(erlang, "genesis_prime_health_ffi", "install_handler")
fn add_handler(id: Atom, counters: Counters) -> Result(Nil, Dynamic)

/// The lines counted so far.
@external(erlang, "genesis_prime_health_ffi", "counts")
pub fn counts(counters: Counters) -> Counts

/// Takes the next sequence number.
@external(erlang, "genesis_prime_health_ffi", "next_seq")
pub fn next_seq(counters: Counters) -> Int

/// Takes the next generation number.
@external(erlang, "genesis_prime_health_ffi", "next_generation")
pub fn next_generation(counters: Counters) -> Int

/// Whether a coverage check has failed in this VM.
@external(erlang, "genesis_prime_health_ffi", "is_lost")
pub fn is_lost(counters: Counters) -> Bool

/// Latches that a coverage check has failed.
@external(erlang, "genesis_prime_health_ffi", "set_lost")
pub fn set_lost(counters: Counters) -> Nil

/// What the logger holds that decides whether the handler `id` with these
/// counters sees a warning.
@external(erlang, "genesis_prime_health_ffi", "read_logger")
pub fn read_logger(handler: Atom, counters: Counters) -> LoggerView

/// The runtime's uptime in milliseconds, the memory in use in bytes and the
/// number of processes.
@external(erlang, "genesis_prime_health_ffi", "vm")
pub fn vm() -> #(Int, Int, Int)

/// Turns on the schedulers' wall time, counted for as long as the calling
/// process lives.
@external(erlang, "genesis_prime_health_ffi", "enable_wall_time")
pub fn enable_wall_time() -> Nil

/// What a refused handler install says: the handler's id and the reason, and
/// nothing of the handler's config.
@external(erlang, "genesis_prime_health_ffi", "boot_error_text")
pub fn boot_error_text(handler: Atom, reason: Dynamic) -> String
