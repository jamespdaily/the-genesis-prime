//// The play server's health report: what the sampler reads from the runtime, the counters the
//// logger's handler adds to, and the settings the server's tree starts the sampler with.
////
//// The counters have no owner process: every logging process adds to them and one sampler
//// reads them, so they are an OTP `counters` reference that outlives every sampler (the one
//// exception to one owner for each piece of state, which Jim approved on 2026-12-05).

import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/health/coverage.{
  type Known, type LoggerView, Filter, Known,
}
import genesis_prime/platform/health/look.{type Outcome}
import genesis_prime/platform/health/report.{type Counts, type Reading}
import genesis_prime/platform/health/tree.{type Key}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/option.{type Option}
import gleam/otp/supervision.{type ChildSpecification}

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
    /// The looker, which the status supervisor starts beside the sampler; none when there is no
    /// look file to write.
    look: Option(LookChild),
  )
}

/// The looker as `Settings` holds it, with the type of what the registry lists erased (`Settings`
/// is not generic): what a reader of the settings can see of it, and how the status supervisor
/// starts it as a permanent child with the shutdown time it is given (`looker.child`).
pub type LookChild {
  LookChild(
    file: String,
    period_ms: Int,
    registry_bound_ms: Int,
    ask_bound_ms: Int,
    supervised: fn(Int) -> ChildSpecification(Subject(Tick)),
  )
}

/// What the looker is given of one running map: which map and which run it is, and how to ask
/// it for its look. The platform level may not name a map's messages, so the asker's side
/// holds the ask as a function.
pub type Target {
  Target(
    map: MapId,
    incarnation: Int,
    /// Sends the map one `Look` and gives the pid the looker monitors until the answer comes
    /// (`service.call_subject`'s `ToService`), or an error when nothing was sent. `reply` is
    /// called once, in the map's process, with a function that makes the `Outcome` of what the
    /// map said, and never when the map ends first. The map's process only hands that function
    /// over; the looker calls it, in its own process, so the walk over the answer is the
    /// looker's time and a failure in it ends the looker, not the map.
    ask: fn(fn(fn() -> Outcome) -> Nil) -> Result(Pid, Nil),
  )
}

/// Which of the looker's two waits in a tick a `Deadline` ends.
pub type Wait {
  /// The wait for the registry's list.
  ForListing
  /// The wait for the maps' answers, all asked at once.
  ForAnswers
}

/// The end of one wait of one tick: the looker asks for it when the wait begins and it comes
/// back as a message after the bound. One that comes when its wait has ended, or in a later
/// wait, ends nothing.
pub type Deadline {
  Deadline(tick: Int, wait: Wait)
}

/// What the looker is started with: the one file it writes, the time between the end of one
/// write and the next tick, the bounds on its two kinds of ask, and the seams a test drives by
/// hand. `running` is what the listing gives for each map (the registry's `RunningMap` in the
/// server), which `target_of` turns into a `Target`.
pub type LookSettings(running) {
  LookSettings(
    /// The one file the looker writes (`look_file.write`).
    file: String,
    /// The counters `seq` and `generation` are taken from; the looker's own, since the sampler
    /// takes from its own.
    counters: Counters,
    /// The time between the end of one write and the next tick. A guess until the paired load
    /// run sets it: 2000 ms in the server.
    period_ms: Int,
    /// How long the looker waits for the registry's list. A guess until the paired load run
    /// sets it: 200 ms in the server.
    registry_bound_ms: Int,
    /// How long the looker waits for the maps' answers, all asked at once. A guess until the
    /// paired load run sets it: 200 ms in the server.
    ask_bound_ms: Int,
    /// Asks the registry for the running maps with `reply` as the reply subject the looker
    /// owns, and gives the registry's pid, or an error when nothing is running there.
    ask_running: fn(Subject(List(running))) -> Result(Pid, Nil),
    target_of: fn(running) -> Target,
    /// Asks for `deadline` to be sent to `subject` after the bound in milliseconds: a timer in
    /// production (`production_deadline`), the test's own hand in a test, as `schedule` is. A
    /// wait ends when its deadline comes, so no wait of the looker runs on a clock of its own.
    deadline: fn(Subject(Deadline), Deadline, Int) -> Nil,
    /// Asks for the next `Tick` after `period_ms`: a timer in production, the test's own hand
    /// in a test, as `Settings.schedule` does.
    schedule: fn(Subject(Tick), Int) -> Nil,
    /// The node's uptime in milliseconds: `vm`'s first value in production, the test's own in a
    /// test.
    clock: fn() -> Int,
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

/// Asks the timer for `deadline` to `subject` after `delay_ms`.
pub fn production_deadline(
  subject: Subject(Deadline),
  deadline: Deadline,
  delay_ms: Int,
) -> Nil {
  let _timer = process.send_after(subject, delay_ms, deadline)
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

/// The runtime's uptime in milliseconds.
@external(erlang, "genesis_prime_health_ffi", "uptime_ms")
pub fn uptime_ms() -> Int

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
