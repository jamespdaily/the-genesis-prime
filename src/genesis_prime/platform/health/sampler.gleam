//// The sampler: one actor that, each tick, reads the runtime, the logger and the counters and
//// writes one framed record to the health file with one truncating write.

import genesis_prime/platform/health/coverage
import genesis_prime/platform/health/health.{
  type Settings, type Tick, type Watched, Tick,
}
import genesis_prime/platform/health/report.{
  type Notice, type Reading, type Report, type Streak, FirstFailure, NoNotice,
  Report, Writing, WritingAgain,
}
import genesis_prime/platform/health/tree.{
  type Counted, type Key, type Seen, Counted,
}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result
import gleam/string
import simplifile.{type FileError}

/// What the sampler holds between ticks: its settings, its generation, its own subject, the
/// reading its next share is taken from, whether its last write failed and what it has seen of
/// each watched supervisor. The tally of restarts lives here and starts again at 0 when the
/// sampler restarts.
type State {
  State(
    settings: Settings,
    generation: Int,
    subject: Subject(Tick),
    previous: Option(Reading),
    streak: Streak,
    seen: Dict(Key, Seen(Pid)),
  )
}

/// The sampler as a permanent child of the status supervisor, with the
/// shutdown time the settings give.
pub fn supervised(settings: Settings) -> ChildSpecification(Subject(Tick)) {
  supervision.worker(fn() { start(settings) })
  |> supervision.restart(supervision.Permanent)
  |> supervision.timeout(ms: settings.shutdown_ms)
}

fn start(settings: Settings) -> actor.StartResult(Subject(Tick)) {
  actor.new_with_initialiser(5000, fn(subject) {
    let generation = health.next_generation(settings.counters)
    health.enable_wall_time()
    process.send(subject, Tick)
    Ok(
      actor.initialised(State(
        settings:,
        generation:,
        subject:,
        previous: None,
        streak: Writing,
        seen: dict.new(),
      ))
      |> actor.returning(subject),
    )
  })
  |> actor.on_message(handle)
  |> actor.start
}

/// One tick: reads the runtime, the logger and the counters, writes one record with one
/// truncating write, says so once when the writing stops or starts again, and asks for the next
/// tick after the write has ended, so a slow disk stretches the period and ticks never queue.
/// The sequence number is taken whether or not the write works. Each watched supervisor is
/// asked for its count in turn, each call bounded by the settings, so a stuck supervisor delays
/// the tick by at most that bound and shows as no answer; the sampler asks only the supervisors
/// the settings name, which answer the request.
fn handle(state: State, _tick: Tick) -> actor.Next(State, Tick) {
  let settings = state.settings
  let counters = settings.counters
  let seq = health.next_seq(counters)
  let #(uptime_ms, memory_bytes, processes) = health.vm()
  let reading = settings.sample()
  let #(log, lost) =
    coverage.log_field(
      health.read_logger(settings.handler, counters),
      settings.known,
      health.counts(counters),
      health.is_lost(counters),
    )
  latch(counters, lost)
  let #(tree, seen) = count_supervisors(settings, state.seen)
  let current =
    Report(
      generation: state.generation,
      seq:,
      uptime_ms:,
      busy_share: report.busy_share(state.previous, reading),
      memory_bytes:,
      processes:,
      log:,
      tree:,
    )
  let written = write(settings.file, current)
  let #(streak, notice) =
    report.after_attempt(state.streak, result.is_ok(written))
  say(notice, settings.file, written)
  settings.schedule(state.subject, settings.period_ms)
  actor.continue(State(..state, previous: Some(reading), streak:, seen:))
}

/// The report's tree for this tick and the tally after it: none when nothing is watched, else
/// each watched supervisor with its count, or none when it gave no answer.
///
/// Gaps: the sampler does not know why a supervisor is silent (no process, a stuck one and one that
/// ends while asked all show as none). A supervisor that never answers is sent one count request
/// per tick, and each stays in its queue until it is served. The restart tally is `tree.seen_after`'s
/// lower bound.
fn count_supervisors(
  settings: Settings,
  seen: Dict(Key, Seen(Pid)),
) -> #(Option(tree.Tree), Dict(Key, Seen(Pid))) {
  use <- bool.guard(when: settings.supervisors == [], return: #(None, seen))
  let #(seen, entries) =
    list.map_fold(settings.supervisors, seen, fn(seen, watched) {
      let before = dict.get(seen, watched.key) |> result.unwrap(tree.unseen())
      let #(entry, after) = look(watched, settings.count_bound_ms, before)
      #(dict.insert(seen, watched.key, after), #(watched.key, entry))
    })
  #(Some(dict.from_list(entries)), seen)
}

/// One look at a supervisor: finds its process, tallies the pid, and asks it for its count. The
/// tally takes the pid whether or not the count is answered, so a replacement whose count times
/// out is still seen; the entry is none when no process holds the name or it does not answer
/// within the bound.
fn look(
  watched: Watched,
  bound_ms: Int,
  before: Seen(Pid),
) -> #(Option(Counted), Seen(Pid)) {
  let found = option.from_result(watched.find())
  let after = tree.seen_after(before, found)
  let entry =
    option.then(found, fn(pid) {
      health.children(pid, bound_ms:)
      |> result.map(fn(active) { Counted(active:, restarts: after.restarts) })
      |> option.from_result
    })
  #(entry, after)
}

/// Records in the counters that a coverage check has failed, which stays for the rest of the
/// VM.
fn latch(counters: health.Counters, lost: Bool) -> Nil {
  use <- bool.guard(when: !lost, return: Nil)
  health.set_lost(counters)
}

/// The one write of a tick: the framed record replaces the file's content.
fn write(file: String, current: Report) -> Result(Nil, FileError) {
  simplifile.write(file, report.frame(report.encode(current)))
}

/// What a write's end says to the log: one warning when the writing stops, one line at info
/// when it starts again, nothing for the ticks between.
fn say(notice: Notice, file: String, written: Result(Nil, FileError)) -> Nil {
  case notice, written {
    FirstFailure, Error(error) ->
      runtime.log(
        step.LogWarning,
        "The health report could not be written to "
          <> file
          <> " ("
          <> string.inspect(error)
          <> "); it is tried again each period",
        step.no_one,
      )
    WritingAgain, _ ->
      runtime.log(
        step.LogInfo,
        "The health report is written again to " <> file,
        step.no_one,
      )
    FirstFailure, Ok(Nil) | NoNotice, _ -> Nil
  }
}
