//// What the dashboard's reading tests share: the text the state script prints
//// when everything is healthy (`scripts/workflow/play_service/state.sh`'s contract, one
//// `key=value` line for each fact; the health fact is three lines, the folder
//// and the file's bytes as hex), changes to it, and the reading that text gives,
//// written out value by value.

import genesis_prime/platform/health/report as health_report
import genesis_prime/platform/health/tree.{type Tree, Counted}
import gleam/bit_array
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import tools/dashboard/history
import tools/dashboard/host_reading.{
  type Outcome, type Reading, type Section, Database, Fresh, LiveLockFree,
  MachineUp, Never, Ran, Reading, Server, Stale, UpdateLockFree, Updater,
}
import tools/dashboard/script
import tools/dashboard/soak_reading.{type Bots, Outcome, Running, Soak}

/// What would make a page or a card do something: a control, a link, or a form.
pub const controls = [
  "<button", "<form", "<input", "<select", "<textarea", "<a ", "<a>", "<link",
  "href", "type=\"submit\"",
]

/// The last line of the updater's log in a planted report.
pub const last_line = "2026-11-20 02:41:58 play-service: replacing genesis-play"

/// The sitting folder a healthy report's health file is in.
pub const health_folder = "2026-12-05-102458-play-b0ad5aa"

/// A later play sitting's folder: a newer name than `health_folder`, as a
/// restarted server makes.
pub const newer_health_folder = "2026-12-05-110112-play-c1d2e3f"

/// A health report as the Overview holds it: with the folder it was read from,
/// `health_folder`.
pub fn shown_health(report: health_report.Report) -> host_reading.Health {
  host_reading.Health(folder: health_folder, report:)
}

/// The sequence number of every sample the history holds, oldest first.
pub fn seqs(ring: history.History) -> List(Int) {
  list.map(history.samples(ring), fn(sample) { sample.seq })
}

/// The health report a healthy report holds.
pub fn healthy_health() -> health_report.Report {
  health_report.Report(
    generation: 2,
    seq: 12,
    uptime_ms: 60_000,
    busy_share: Some(0.123),
    memory_bytes: 123_456_789,
    processes: 1234,
    log: Some(health_report.Counts(warning: 3, error: 1, critical_or_worse: 0)),
    tree: None,
  )
}

/// A supervision tree as the server writes it: the store with 2 children, the writers with 1,
/// the creatures with 2400 and the units with 3, none restarted, and the maps not answering.
pub fn supervision() -> Option(Tree) {
  Some(
    dict.from_list([
      #(tree.Store, Some(Counted(active: 2, restarts: 0))),
      #(tree.Writers, Some(Counted(active: 1, restarts: 0))),
      #(tree.Creatures, Some(Counted(active: 2400, restarts: 0))),
      #(tree.Units, Some(Counted(active: 3, restarts: 0))),
      #(tree.Maps, None),
    ]),
  )
}

/// `supervision` with 2 restarts seen for the creatures.
pub fn supervision_with_a_restart() -> Option(Tree) {
  Some(
    dict.from_list([
      #(tree.Store, Some(Counted(active: 2, restarts: 0))),
      #(tree.Writers, Some(Counted(active: 1, restarts: 0))),
      #(tree.Creatures, Some(Counted(active: 2400, restarts: 2))),
      #(tree.Units, Some(Counted(active: 3, restarts: 0))),
      #(tree.Maps, None),
    ]),
  )
}

/// The health a reading holds when a report that is healthy but for `supervision`
/// as its tree was read at 10 s.
pub fn health_with_tree(
  supervision: Option(Tree),
) -> Section(host_reading.Health) {
  Fresh(
    shown_health(health_report.Report(..healthy_health(), tree: supervision)),
    10_000,
  )
}

/// A history of one segment with two samples 5 s apart, the newer seen at `at`:
/// each chart has a run of two points to draw.
pub fn history_of_two_samples(at at: Int) -> history.History {
  history.History(segments: [
    history.Segment(folder: "a", generation: 1, samples: [
      history.Sample(
        at_ms: at - 5000,
        generation: 1,
        seq: 1,
        uptime_ms: 5000,
        busy_share: Some(0.2),
        memory_bytes: 100_000_000,
        processes: 1000,
        log: None,
      ),
      history.Sample(
        at_ms: at,
        generation: 1,
        seq: 2,
        uptime_ms: 10_000,
        busy_share: Some(0.4),
        memory_bytes: 120_000_000,
        processes: 1100,
        log: None,
      ),
    ]),
  ])
}

/// The text of a health report's file: the record the play server writes.
pub fn record_text(report: health_report.Report) -> String {
  health_report.frame(health_report.encode(report))
}

/// The bytes of a health report's file as the script prints them: the record
/// as lowercase hex.
pub fn record_hex(report: health_report.Report) -> String {
  hex_of(record_text(report))
}

/// The lowercase hex of a text's bytes, two digits each.
pub fn hex_of(text: String) -> String {
  bit_array.base16_encode(bit_array.from_string(text)) |> string.lowercase
}

/// The three lines the script prints for a health file it read, with `hex` as
/// the file's bytes.
pub fn health_lines(hex hex: String) -> List(#(String, String)) {
  [#("health", "read"), #("health_folder", health_folder), #("health_hex", hex)]
}

/// The launcher's last line in a planted report.
pub const soak_last_line =
  "run 2026-12-05-043324 starts: 2 bots of 30 minutes, ports 16600,33115,34000"

/// The soak run that is going in a healthy report, and the one before it.
pub const soak_run = "2026-12-05-043324"

pub const soak_run_before = "2026-12-05-010011"

/// The host's clock in a healthy report: 62 s after the going run's last memory
/// line.
pub const soak_now = 1_796_490_881

/// What the script prints for the soak with a run going (the tails of two real
/// runs of this host, cut to their first and last events): the lock held by a
/// launcher, the going run's folder then the one before it, newest first, each
/// with its events, its first and last memory lines.
pub fn soak_lines() -> List(#(String, String)) {
  [
    #("soak", "read"),
    #("soak_now", "1796490881"),
    #("soak_lock", "held"),
    #("soak_lock_pid", "14282"),
    #("soak_last_line", soak_last_line),
    #("soak_run", soak_run),
    #("soak_event", "t=1796463236 server started"),
    #("soak_event", "t=1796463504 bot 1 started"),
    #("soak_event", "t=1796463504 bot 2 started"),
    #("soak_rss_first", "rss t=1796463509 mib=1996"),
    #("soak_rss_last", "rss t=1796490819 mib=200"),
    #("soak_run", soak_run_before),
    #("soak_event", "t=1796450448 server started"),
    #("soak_event", "t=1796450723 bot 1 started"),
    #("soak_event", "t=1796462888 stop asked: live lock"),
    #("soak_event", "t=1796462893 bot 1 ended"),
    #("soak_rss_first", "rss t=1796450728 mib=1668"),
    #("soak_rss_last", "rss t=1796462834 mib=254"),
  ]
}

/// What the run before the going one came to: stopped for a live session after
/// 12,440 s, with no alarm and no early bot end.
pub fn run_before() -> soak_reading.Outcome {
  Outcome(
    run: Some(soak_run_before),
    end: soak_reading.StoppedForLiveSession,
    length_s: Some(12_440),
    alarms: [],
    early_ends: 0,
    first_mib: Some(1668),
    last_mib: Some(254),
  )
}

/// The Bots value `soak_lines` gives.
pub fn healthy_bots() -> Bots {
  healthy_bots_saying(soak_last_line)
}

/// The Bots value `soak_lines` gives when the launcher's last line is `line`.
pub fn healthy_bots_saying(line: String) -> Bots {
  Soak(
    standing: Running(run: soak_run, mib: 200, age_s: 62),
    last: Some(run_before()),
    cooldown_left_s: None,
    last_line: line,
  )
}

/// What the script prints with everything healthy and nobody connected.
pub fn healthy_lines() -> List(#(String, String)) {
  list.flatten([
    [
      #("machine", "up"),
      #("server", "running"),
      #("server_ready", "yes"),
      #("server_revision", "9d2015a0"),
      #("server_address", "192.168.1.5"),
      #("database", "running"),
      #("database_ready", "yes"),
      #("game_connections", "0"),
      #("held", "no"),
      #("update_lock", "free"),
      #("live_lock", "free"),
      #("updater_last_line", last_line),
    ],
    health_lines(hex: record_hex(healthy_health())),
    soak_lines(),
  ])
}

/// A change to the healthy lines: a key set to a value (added when the
/// healthy lines have none), or a key left out.
pub type Change {
  Set(key: String, value: String)
  Drop(key: String)
}

/// The healthy lines with the changes made.
pub fn changed(changes: List(Change)) -> List(#(String, String)) {
  let touched = list.map(changes, fn(change) { change.key })
  let kept =
    list.filter(healthy_lines(), fn(line) { !list.contains(touched, line.0) })
  let set =
    list.filter_map(changes, fn(change) {
      case change {
        Set(key:, value:) -> Ok(#(key, value))
        Drop(..) -> Error(Nil)
      }
    })
  list.append(kept, set)
}

/// The changes that leave the report with no soak fact at all: a report of a
/// script that does not print the soak.
pub fn soak_dropped() -> List(Change) {
  list.map(soak_lines(), fn(line) { Drop(line.0) })
}

/// The changes that leave the report with the soak word `word` and the lines
/// `others`, and no other soak fact.
pub fn soak_is(word: String, others: List(Change)) -> List(Change) {
  list.flatten([soak_dropped(), [Set("soak", word)], others])
}

/// The lines as the script prints them.
pub fn text(lines: List(#(String, String))) -> BitArray {
  list.map(lines, fn(line) { line.0 <> "=" <> line.1 <> "\n" })
  |> string.concat
  |> bit_array.from_string
}

/// A good state script run (status 0) whose lines are the healthy ones with
/// `changes`, as the poller hands it over.
pub fn good_run(changes: List(Change)) -> Outcome {
  Ran(Ok(script.Finished(output: text(changed(changes)), status: 0)))
}

/// The server a healthy report holds.
pub fn running_server() -> host_reading.Server {
  Server(
    state: host_reading.ContainerRunning,
    revision: Some("9d2015a0"),
    address: Some("192.168.1.5"),
    ready: True,
  )
}

/// The database a healthy report holds.
pub fn ready_database() -> host_reading.Database {
  Database(state: host_reading.ContainerRunning, ready: True)
}

/// The updater a healthy report holds.
pub fn idle_updater() -> host_reading.Updater {
  Updater(held: False, lock: UpdateLockFree, last_line:)
}

/// How the facts of a reading stand: all fresh as of a read, all stale since a
/// read for a cause, or none ever read for a reason.
pub type Freshness {
  AllFresh(read_ms: Int)
  AllStale(cause: host_reading.Cause, read_ms: Int)
  AllNever(reason: String)
}

fn section(value: a, freshness: Freshness) -> Section(a) {
  case freshness {
    AllFresh(read_ms:) -> Fresh(value, read_ms)
    AllStale(cause:, read_ms:) -> Stale(value, cause, read_ms)
    AllNever(reason:) -> Never(reason)
  }
}

/// The reading composed at `composed_ms` that holds the facts of the healthy
/// lines, every fact in the same freshness. The one place the eight facts are
/// listed.
pub fn every_fact(
  composed_ms composed_ms: Int,
  freshness freshness: Freshness,
) -> Reading {
  Reading(
    composed_ms:,
    machine: section(MachineUp, freshness),
    server: section(running_server(), freshness),
    connections: section(0, freshness),
    database: section(ready_database(), freshness),
    updater: section(idle_updater(), freshness),
    live_lock: section(LiveLockFree, freshness),
    health: section(shown_health(healthy_health()), freshness),
    bots: section(healthy_bots(), freshness),
    history: history.empty(),
  )
}

/// The reading the healthy lines give when read at `at`, every fact fresh.
pub fn fresh(at: Int) -> Reading {
  every_fact(composed_ms: at, freshness: AllFresh(at))
}
