//// The rig of the sampler tests: a folder, a feed of scheduler readings, counters, and the
//// sampler's settings with the two seams a test drives by hand. `schedule` sends the sampler's
//// own subject to the test, which sends the next `Tick` itself, so no test names a clock; `sample`
//// takes the reading the test put in the feed. The status supervisor is started as a child of
//// the test's process, which owns it.

import genesis_prime/platform/health/coverage.{
  HandlerView, Known, LoggerView, PrimaryView,
}
import genesis_prime/platform/health/health.{
  type Counters, type Settings, type Tick, Settings, Tick,
}
import genesis_prime/platform/health/report.{
  type Reading, type Report, Reading, Report,
}
import genesis_prime/platform/health/status
import genesis_prime/platform/health/tree.{type Tree}
import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Pid, type Subject}
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/string
import simplifile
import support/event_wait
import support/health_logger_support.{type Names}
import support/reading_feed.{type Feed}
import support/supervisor_children
import tools/open_wait

pub type Rig {
  Rig(
    folder: String,
    file: String,
    feed: Feed,
    /// The sampler's subjects arrive here, one for each tick that ended.
    ticks: Subject(Subject(Tick)),
    counters: Counters,
    names: Names,
    settings: Settings,
  )
}

/// A reading of normal scheduler 1 with this active and total time.
pub fn reading(active active: Int, total total: Int) -> Reading {
  Reading(online: 1, times: Some([#(1, active, total)]))
}

/// A rig over a folder: the file is `health.rec` in it, the handler is not installed, and the
/// settings carry no filters as known.
pub fn rig(folder folder: String) -> Rig {
  let feed = reading_feed.new()
  let ticks = process.new_subject()
  let counters = health.new_counters()
  let names = health_logger_support.new_names()
  Rig(
    folder:,
    file: folder <> "/health.rec",
    feed:,
    ticks:,
    counters:,
    names:,
    settings: Settings(
      file: folder <> "/health.rec",
      counters:,
      period_ms: 5000,
      schedule: fn(sampler, _delay_ms) { process.send(ticks, sampler) },
      sample: fn() { reading_feed.take(feed) },
      restart_intensity: 3,
      restart_period_s: 60,
      shutdown_ms: 60_000,
      handler: names.handler,
      known: Known(primary: [], handler: []),
      supervisors: [],
      count_bound_ms: 200,
    ),
  )
}

/// The rig with the handler installed by `health.install` under the test's own id, the test's
/// domain filter on it, and as known the primary filters the node holds now (the test VM's own,
/// and what `known_filters` adds after it) and the handler's own filter. The handler is removed
/// when the test's process ends.
pub fn with_handler(rig: Rig) -> Rig {
  // The handler counts every line of the node from the moment `install` adds it until the
  // filter stands, so it holds other counters until then.
  health.install(Settings(..rig.settings, counters: health.new_counters()))
  health_logger_support.remove_handler_when_owner_ends(rig.names.handler)
  health_logger_support.add_domain_filter(rig.names.handler, rig.names.domain)
  health_logger_support.give_counters(rig.names.handler, rig.counters)
  known_here(rig)
}

/// The rig with `known` read again from the logger, for a test that adds a primary filter of its
/// own after the handler.
pub fn known_here(rig: Rig) -> Rig {
  let known = case health.read_logger(rig.names.handler, rig.counters) {
    LoggerView(
      handler: Some(HandlerView(filters:, ..)),
      primary: PrimaryView(filters: primary, ..),
      ..,
    ) -> Known(primary:, handler: filters)
    LoggerView(handler: None, primary: PrimaryView(filters: primary, ..), ..) ->
      Known(primary:, handler: [])
    coverage.Unreadable -> Known(primary: [], handler: [])
  }
  Rig(..rig, settings: Settings(..rig.settings, known:))
}

/// Puts the reading the next tick takes.
pub fn feed(rig: Rig, reading: Reading) -> Nil {
  reading_feed.put(rig.feed, reading)
}

/// Starts the status supervisor and waits until the sampler's first tick, which it makes itself
/// when it starts, has ended. The test feeds that tick's reading first. Returns the supervisor's
/// process and the sampler's subject.
pub fn start(rig: Rig) -> #(Pid, Subject(Tick)) {
  let assert Ok(actor.Started(pid: status, ..)) = status.start(rig.settings)
    as "the status supervisor starts"
  #(status, await_tick(rig))
}

/// The sampler the status supervisor runs once it is not the process `killed`: waits until the
/// supervisor has started the replacement, which may still be inside its first tick.
pub fn replacement_of(status: Pid, killed: Pid) -> Pid {
  event_wait.until("the status supervisor runs a new sampler", fn() {
    case supervisor_children.in_start_order(status) {
      [pid] -> pid != killed
      _ -> False
    }
  })
  let assert [pid] = supervisor_children.in_start_order(status)
    as "the status supervisor runs one sampler"
  pid
}

/// Waits until a tick has ended and the sampler asks for the next one; returns the sampler's
/// subject.
pub fn await_tick(rig: Rig) -> Subject(Tick) {
  open_wait.received(rig.ticks, "the sampler's request for its next tick")
}

/// Puts `reading`, sends a tick, and waits until that tick has ended.
pub fn tick(
  rig: Rig,
  sampler: Subject(Tick),
  reading: Reading,
) -> Subject(Tick) {
  feed(rig, reading)
  tick_unfed(rig, sampler)
}

/// Sends a tick and waits until it has ended, for a rig whose `sample` is not the feed.
pub fn tick_unfed(rig: Rig, sampler: Subject(Tick)) -> Subject(Tick) {
  process.send(sampler, Tick)
  await_tick(rig)
}

/// Kills the sampler from outside.
pub fn kill(sampler: Subject(Tick)) -> Nil {
  process.kill(pid_of(sampler))
}

/// The sampler's process.
pub fn pid_of(sampler: Subject(Tick)) -> Pid {
  let assert Ok(pid) = process.subject_owner(sampler)
    as "the sampler's subject has an owner"
  pid
}

/// The whole text of the health file.
pub fn text(rig: Rig) -> String {
  let assert Ok(text) = simplifile.read(rig.file) as "the health file is read"
  text
}

/// What `latest` makes of the health file now.
pub fn latest(rig: Rig) -> Option(Report) {
  report.latest(text(rig))
}

/// The handler's id.
pub fn handler(rig: Rig) -> Atom {
  rig.names.handler
}

/// The names of the keys of a JSON object's top level, in order.
pub fn keys_of(json_text: String) -> List(String) {
  let assert Ok(object) =
    json.parse(json_text, decode.dict(decode.string, decode.dynamic))
    as "the report's text is one JSON object"
  dict.keys(object) |> list.sort(string.compare)
}

/// What a report says of the tick that wrote it: its busy share, generation and sequence.
pub fn facts(rig: Rig) -> #(Option(Float), Int, Int) {
  let assert Some(Report(busy_share:, generation:, seq:, ..)) = latest(rig)
    as "the file holds one whole report"
  #(busy_share, generation, seq)
}

/// The file's whole text is exactly one record, one line with its one final newline, and
/// `latest` returns the report of the attempt just written.
pub fn whole_record(
  rig: Rig,
  seq seq: Int,
  generation generation: Int,
) -> Report {
  let text = text(rig)
  let assert Ok(json_text) = report.unframe(text)
    as {
      "the file holds exactly one whole record after attempt "
      <> string.inspect(seq)
    }
  assert text == report.frame(json_text)
    as "the record is one line and one final newline"
  assert list.length(string.split(text, "\n")) == 2
    as "the file holds one line, ended by a newline"
  let assert Some(found) = report.latest(text)
    as { "latest returns the record of attempt " <> string.inspect(seq) }
  assert found.seq == seq as "the attempt the record names"
  assert found.generation == generation as "the generation the record names"
  found
}

/// The rig with these supervisors watched and each count call allowed `bound_ms`.
pub fn watching(
  rig: Rig,
  supervisors: List(health.Watched),
  bound_ms bound_ms: Int,
) -> Rig {
  Rig(
    ..rig,
    settings: Settings(..rig.settings, supervisors:, count_bound_ms: bound_ms),
  )
}

/// The five report keys, each watched by a name that no process holds.
pub fn nobody_holds() -> List(health.Watched) {
  list.map(tree.all(), fn(key) {
    health.watch(key, process.new_name("nobody_holds_" <> tree.key(key)))
  })
}

/// A tree whose five entries are all null.
pub fn all_null() -> Tree {
  dict.from_list(list.map(tree.all(), fn(key) { #(key, None) }))
}

/// The tree of the report in the file now.
pub fn tree_of(rig: Rig) -> Option(Tree) {
  let assert Some(Report(tree:, ..)) = latest(rig)
    as "the file holds one whole report"
  tree
}
