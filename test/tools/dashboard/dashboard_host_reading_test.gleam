//// The state script's report read into the Overview's facts, and the rule that
//// keeps a fact's last good value when a read does not succeed. Expected
//// values are the `key=value` contract of `scripts/workflow/play_service/state.sh` (its
//// header lists each key and its values) and the Overview's rule: a true state
//// read successfully is never stale, a read that did not succeed leaves the
//// last value, marked stale with the reason and the age since it was read.

import genesis_prime/platform/health/report as health_report
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/host_reading.{
  type Health, type Outcome, type Report, type Section, Database, Fresh, Health,
  HealthUnreadable, LiveLockClient, LiveLockFree, LiveLockGone,
  LiveLockOwnerless, LiveLockRun, MachineDown, MachineUp, Never, Ran, Report,
  Server, Stale, UpdateLockFree, UpdateLockGone, UpdateLockOwnerless,
  UpdateLockRun, Updater, Waiting,
}
import tools/dashboard/script
import tools/dashboard/soak_reading.{type Bots}
import tools/owned_test

/// What `healthy_lines` read must give, written out.
fn healthy_report() -> Report {
  Report(
    machine: Ok(MachineUp),
    server: Ok(Server(
      state: host_reading.ContainerRunning,
      revision: Some("9d2015a0"),
      address: Some("192.168.1.5"),
      ready: True,
    )),
    connections: Ok(0),
    database: Ok(Database(state: host_reading.ContainerRunning, ready: True)),
    updater: Ok(Updater(
      held: False,
      lock: UpdateLockFree,
      last_line: support.last_line,
    )),
    live_lock: Ok(LiveLockFree),
    health: Ok(support.shown_health(support.healthy_health())),
    bots: Ok(support.healthy_bots()),
  )
}

/// What the script prints when there is no play sitting folder: no folder, and
/// the reason.
const no_sitting_folder = [
  support.Set("health", "missing"),
  support.Set("health_reason", "no play sitting folder"),
  support.Drop("health_folder"),
  support.Drop("health_hex"),
]

/// The lines of a report whose machine is down, with no container line and no
/// health line; the soak does not need the machine, and is printed.
fn machine_down_lines() -> List(#(String, String)) {
  list.append(
    [
      #("machine", "down"),
      #("held", "no"),
      #("update_lock", "free"),
      #("live_lock", "free"),
      #("updater_last_line", support.last_line),
    ],
    support.soak_lines(),
  )
}

/// A health read that gave no report, from the folder `support.health_folder`.
fn health_unreadable(
  reason: String,
) -> Result(host_reading.Health, host_reading.HealthUnreadable) {
  Error(HealthUnreadable(folder: Some(support.health_folder), reason:))
}

/// A health read that gave no report and named no folder.
fn health_unreadable_unnamed(
  reason: String,
) -> Result(host_reading.Health, host_reading.HealthUnreadable) {
  Error(HealthUnreadable(folder: None, reason:))
}

type ReadRow {
  ReadRow(name: String, lines: List(#(String, String)), expected: Report)
}

pub fn a_report_gives_each_section_its_state_test() -> Nil {
  use <- owned_test.run(5000)
  let healthy = healthy_report()
  let down = "the Podman machine is down"
  let server = fn(state, revision, address, ready) {
    Ok(Server(state:, revision:, address:, ready:))
  }
  let labels = #(Some("9d2015a0"), Some("192.168.1.5"))
  let database = fn(state, ready) { Ok(Database(state:, ready:)) }
  let updater = fn(held, lock) {
    Ok(Updater(held:, lock:, last_line: support.last_line))
  }
  let first_report =
    health_report.Report(
      ..support.healthy_health(),
      busy_share: None,
      log: None,
    )
  let record = support.record_text(support.healthy_health())
  let flipped = case string.first(record) {
    Ok("0") -> "1" <> string.drop_start(record, 1)
    Ok(_) | Error(Nil) -> "0" <> string.drop_start(record, 1)
  }
  let not_whole = "not a whole health report"
  let with_a_tree =
    health_report.Report(
      ..support.healthy_health(),
      tree: support.supervision(),
    )
  let before_the_tree_field =
    health_report.frame(
      "{\"v\":1,\"generation\":2,\"seq\":12,\"uptime_ms\":61000,\"busy_share\":0.123,\"memory_bytes\":123456789,\"processes\":1234,\"log\":{\"warning\":3,\"error\":1,\"critical_or_worse\":0}}",
    )
  let with_health_hex = fn(hex) {
    support.changed([support.Set("health_hex", hex)])
  }
  let rows = [
    ReadRow("everything healthy", support.healthy_lines(), healthy),
    ReadRow(
      "the machine is down and no container line is printed, but the health lines are",
      list.append(
        machine_down_lines(),
        support.health_lines(hex: support.record_hex(support.healthy_health())),
      ),
      Report(
        ..healthy,
        machine: Ok(MachineDown),
        server: Error(host_reading.Unreadable(down)),
        connections: Error(host_reading.Unreadable(down)),
        database: Error(host_reading.Unreadable(down)),
      ),
    ),
    ReadRow(
      "the machine is down and a report from an older script has no health line",
      machine_down_lines(),
      Report(
        ..healthy,
        machine: Ok(MachineDown),
        server: Error(host_reading.Unreadable(down)),
        connections: Error(host_reading.Unreadable(down)),
        database: Error(host_reading.Unreadable(down)),
        health: health_unreadable_unnamed("the report has no health line"),
      ),
    ),
    ReadRow(
      "the server is stopping",
      support.changed([
        support.Set("server", "stopping"),
        support.Drop("server_ready"),
      ]),
      Report(
        ..healthy,
        server: server(
          host_reading.ContainerStopping,
          labels.0,
          labels.1,
          False,
        ),
      ),
    ),
    ReadRow(
      "the server has exited",
      support.changed([
        support.Set("server", "exited"),
        support.Drop("server_ready"),
      ]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerExited, labels.0, labels.1, False),
      ),
    ),
    ReadRow(
      "the server is created",
      support.changed([
        support.Set("server", "created"),
        support.Drop("server_ready"),
      ]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerCreated, labels.0, labels.1, False),
      ),
    ),
    ReadRow(
      "the server is missing and prints no labels",
      support.changed([
        support.Set("server", "missing"),
        support.Drop("server_ready"),
        support.Drop("server_revision"),
        support.Drop("server_address"),
      ]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerMissing, None, None, False),
      ),
    ),
    ReadRow(
      "the server has no labels",
      support.changed([
        support.Set("server_revision", ""),
        support.Set("server_address", ""),
      ]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerRunning, None, None, True),
      ),
    ),
    ReadRow(
      "the server runs and has not said its ready line",
      support.changed([support.Set("server_ready", "no")]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerRunning, labels.0, labels.1, False),
      ),
    ),
    ReadRow(
      "the server's ready line could not be read",
      support.changed([
        support.Set("server_ready", "unreadable"),
        support.Set("server_ready_reason", "podman exited with status 125"),
      ]),
      Report(
        ..healthy,
        server: Error(host_reading.Unreadable("podman exited with status 125")),
      ),
    ),
    ReadRow(
      "the server's ready line could not be read and no reason is given",
      support.changed([support.Set("server_ready", "unreadable")]),
      Report(
        ..healthy,
        server: Error(host_reading.Unreadable("server_ready could not be read")),
      ),
    ),
    ReadRow(
      "the report has no server_ready line for a running server",
      support.changed([support.Drop("server_ready")]),
      Report(
        ..healthy,
        server: Error(host_reading.Unreadable(
          "the report has no server_ready line",
        )),
      ),
    ),
    ReadRow(
      "the server's ready line is a word that is not yes or no",
      support.changed([support.Set("server_ready", "soon")]),
      Report(
        ..healthy,
        server: Error(host_reading.Unreadable(
          "server_ready is \"soon\", not yes or no",
        )),
      ),
    ),
    ReadRow(
      "the database runs and is not ready",
      support.changed([support.Set("database_ready", "no")]),
      Report(
        ..healthy,
        database: database(host_reading.ContainerRunning, False),
      ),
    ),
    ReadRow(
      "the database has exited",
      support.changed([
        support.Set("database", "exited"),
        support.Set("database_ready", "no"),
      ]),
      Report(..healthy, database: database(host_reading.ContainerExited, False)),
    ),
    ReadRow(
      "the database is missing",
      support.changed([
        support.Set("database", "missing"),
        support.Set("database_ready", "no"),
      ]),
      Report(
        ..healthy,
        database: database(host_reading.ContainerMissing, False),
      ),
    ),
    ReadRow(
      "the service is held",
      support.changed([support.Set("held", "yes")]),
      Report(..healthy, updater: updater(True, UpdateLockFree)),
    ),
    ReadRow(
      "the update lock's owner runs",
      support.changed([
        support.Set("update_lock", "run"),
        support.Set("update_lock_pid", "40826"),
      ]),
      Report(..healthy, updater: updater(False, UpdateLockRun(40_826))),
    ),
    ReadRow(
      "the update lock has no owner yet",
      support.changed([support.Set("update_lock", "ownerless")]),
      Report(..healthy, updater: updater(False, UpdateLockOwnerless)),
    ),
    ReadRow(
      "the update lock's owner is gone",
      support.changed([
        support.Set("update_lock", "gone"),
        support.Set("update_lock_pid", "4242"),
      ]),
      Report(..healthy, updater: updater(False, UpdateLockGone(Some(4242)))),
    ),
    ReadRow(
      "the update lock has no owner and is old",
      support.changed([support.Set("update_lock", "gone")]),
      Report(..healthy, updater: updater(False, UpdateLockGone(None))),
    ),
    ReadRow(
      "a client start holds the live lock",
      support.changed([
        support.Set("live_lock", "client"),
        support.Set("live_lock_kind", "client"),
        support.Set("live_lock_pid", "777"),
      ]),
      Report(..healthy, live_lock: Ok(LiveLockClient(pid: 777, folder: None))),
    ),
    ReadRow(
      "a run holds the live lock from a folder",
      support.changed([
        support.Set("live_lock", "run"),
        support.Set("live_lock_kind", "run"),
        support.Set("live_lock_pid", "888"),
        support.Set("live_lock_folder", "/Users/jimd/sittings/a b"),
      ]),
      Report(
        ..healthy,
        live_lock: Ok(LiveLockRun(
          pid: 888,
          folder: Some("/Users/jimd/sittings/a b"),
        )),
      ),
    ),
    ReadRow(
      "the live lock has no owner yet",
      support.changed([support.Set("live_lock", "ownerless")]),
      Report(
        ..healthy,
        live_lock: Ok(LiveLockOwnerless(kind: None, folder: None)),
      ),
    ),
    ReadRow(
      "the live lock's owner is gone",
      support.changed([
        support.Set("live_lock", "gone"),
        support.Set("live_lock_kind", "run"),
        support.Set("live_lock_pid", "999"),
        support.Set("live_lock_folder", "/sittings/x"),
      ]),
      Report(
        ..healthy,
        live_lock: Ok(LiveLockGone(
          kind: Some("run"),
          pid: Some(999),
          folder: Some("/sittings/x"),
        )),
      ),
    ),
    ReadRow(
      "three game connections",
      support.changed([support.Set("game_connections", "3")]),
      Report(..healthy, connections: Ok(3)),
    ),
    ReadRow(
      "the updater's last line holds an equals sign and spaces and is passed through",
      support.changed([support.Set("updater_last_line", "  a=b  c = d ")]),
      Report(
        ..healthy,
        updater: Ok(Updater(
          held: False,
          lock: UpdateLockFree,
          last_line: "  a=b  c = d ",
        )),
      ),
    ),
    ReadRow(
      "no log gives an empty last line",
      support.changed([support.Set("updater_last_line", "")]),
      Report(
        ..healthy,
        updater: Ok(Updater(held: False, lock: UpdateLockFree, last_line: "")),
      ),
    ),
    ReadRow(
      "a first report has no busy share and no log counts: both are none",
      with_health_hex(support.record_hex(first_report)),
      Report(..healthy, health: Ok(support.shown_health(first_report))),
    ),
    ReadRow(
      "a record with a tree reads as a report with it",
      with_health_hex(support.record_hex(with_a_tree)),
      Report(..healthy, health: Ok(support.shown_health(with_a_tree))),
    ),
    ReadRow(
      "a record written before the tree field reads with no tree",
      with_health_hex(support.hex_of(before_the_tree_field)),
      Report(
        ..healthy,
        health: Ok(support.shown_health(
          health_report.Report(
            ..support.healthy_health(),
            uptime_ms: 61_000,
            seq: 12,
            tree: None,
          ),
        )),
      ),
    ),
    ReadRow(
      "an empty health file",
      with_health_hex(""),
      Report(..healthy, health: health_unreadable("the health report is empty")),
    ),
    ReadRow(
      "a cut record",
      with_health_hex(support.hex_of(string.drop_end(record, 5))),
      Report(..healthy, health: health_unreadable(not_whole)),
    ),
    ReadRow(
      "a record with a flipped checksum digit",
      with_health_hex(support.hex_of(flipped)),
      Report(..healthy, health: health_unreadable(not_whole)),
    ),
    ReadRow(
      "hex of odd length",
      with_health_hex("abc"),
      Report(
        ..healthy,
        health: health_unreadable(
          "the health report's hex has an odd number of digits",
        ),
      ),
    ),
    ReadRow(
      "hex with a character that is not a hex digit",
      with_health_hex("0g"),
      Report(
        ..healthy,
        health: health_unreadable(
          "the health report's hex holds a character that is not a hex digit",
        ),
      ),
    ),
    ReadRow(
      "bytes that are not text",
      with_health_hex("ff"),
      Report(
        ..healthy,
        health: health_unreadable("the health report is not text"),
      ),
    ),
    ReadRow(
      "the health file is missing: the script's reason, folder included",
      support.changed([
        support.Set("health", "missing"),
        support.Set(
          "health_reason",
          "no health.rec in " <> support.health_folder,
        ),
        support.Drop("health_hex"),
      ]),
      Report(
        ..healthy,
        health: health_unreadable("no health.rec in " <> support.health_folder),
      ),
    ),
    ReadRow(
      "the health file cannot be read: the script's reason",
      support.changed([
        support.Set("health", "unreadable"),
        support.Set(
          "health_reason",
          "health.rec in " <> support.health_folder <> " could not be read",
        ),
        support.Drop("health_hex"),
      ]),
      Report(
        ..healthy,
        health: health_unreadable(
          "health.rec in " <> support.health_folder <> " could not be read",
        ),
      ),
    ),
    ReadRow(
      "a read health file with no hex line",
      support.changed([support.Drop("health_hex")]),
      Report(
        ..healthy,
        health: health_unreadable("the report has no health_hex line"),
      ),
    ),
    ReadRow(
      "a health word the dashboard does not know",
      support.changed([support.Set("health", "weird")]),
      Report(..healthy, health: health_unreadable("the health is \"weird\"")),
    ),
    ReadRow(
      "a report from an older script has no health line",
      support.changed([
        support.Drop("health"),
        support.Drop("health_folder"),
        support.Drop("health_hex"),
      ]),
      Report(
        ..healthy,
        health: health_unreadable_unnamed("the report has no health line"),
      ),
    ),
    ReadRow(
      "no play sitting folder: the script names none and says why",
      support.changed(no_sitting_folder),
      Report(
        ..healthy,
        health: health_unreadable_unnamed("no play sitting folder"),
      ),
    ),
    ReadRow(
      "a health file read with no folder line: the report is refused, as it cannot say whose it is",
      support.changed([support.Drop("health_folder")]),
      Report(
        ..healthy,
        health: health_unreadable_unnamed(
          "the report has no health_folder line",
        ),
      ),
    ),
    ReadRow(
      "a report read from a newer sitting's folder carries that folder",
      support.changed([
        support.Set("health_folder", support.newer_health_folder),
      ]),
      Report(
        ..healthy,
        health: Ok(Health(
          folder: support.newer_health_folder,
          report: support.healthy_health(),
        )),
      ),
    ),
    ReadRow(
      "a newer sitting's file that is cut: the reason, with the newer folder named",
      support.changed([
        support.Set("health_folder", support.newer_health_folder),
        support.Set("health_hex", support.hex_of(string.drop_end(record, 5))),
      ]),
      Report(
        ..healthy,
        health: Error(HealthUnreadable(
          folder: Some(support.newer_health_folder),
          reason: not_whole,
        )),
      ),
    ),
    ReadRow(
      "the soak is read with a run going: the bots fact is the judged soak",
      support.healthy_lines(),
      Report(..healthy, bots: Ok(support.healthy_bots())),
    ),
    ReadRow(
      "the host has no soak folder: no soak run on this host",
      support.changed(support.soak_is("missing", [])),
      Report(..healthy, bots: Ok(soak_reading.NoSoak)),
    ),
    ReadRow(
      "the script could not read the soak: its reason, and every other fact as it was",
      support.changed(
        support.soak_is("unreadable", [
          support.Set("soak_reason", "the soak folder could not be listed"),
        ]),
      ),
      Report(
        ..healthy,
        bots: Error(host_reading.Unreadable(
          "the soak folder could not be listed",
        )),
      ),
    ),
    ReadRow(
      "the script could not read the soak and gave no reason",
      support.changed(support.soak_is("unreadable", [])),
      Report(
        ..healthy,
        bots: Error(host_reading.Unreadable("the soak could not be read")),
      ),
    ),
    ReadRow(
      "a soak word the dashboard does not know",
      support.changed(support.soak_is("weird", [])),
      Report(
        ..healthy,
        bots: Error(host_reading.Unreadable("the soak is \"weird\"")),
      ),
    ),
    ReadRow(
      "a report from an older script has no soak line",
      support.changed(support.soak_dropped()),
      Report(
        ..healthy,
        bots: Error(host_reading.Unreadable("the report has no soak line")),
      ),
    ),
    ReadRow(
      "a read soak with no clock line is not readable, and no age is made from nothing",
      support.changed([support.Drop("soak_now")]),
      Report(
        ..healthy,
        bots: Error(host_reading.Unreadable("the report has no soak_now line")),
      ),
    ),
    ReadRow(
      "the launcher's last line holds an equals sign and spaces and is passed through",
      support.changed([support.Set("soak_last_line", "  a=b  c = d ")]),
      Report(..healthy, bots: Ok(support.healthy_bots_saying("  a=b  c = d "))),
    ),
  ]
  list.each(rows, fn(row) {
    assert host_reading.parse(support.text(row.lines)) == Ok(row.expected)
      as row.name
  })
}

/// A good state script run (status 0) whose lines are the healthy ones with
/// `changes`, as the poller hands it over.
fn good_run(changes: List(support.Change)) -> Outcome {
  Ran(
    Ok(script.Finished(
      output: support.text(support.changed(changes)),
      status: 0,
    )),
  )
}

/// A read in which the health file of the play sitting `folder`, the newest,
/// holds `hex`.
fn file_in(folder: String, hex: String) -> Outcome {
  good_run([
    support.Set("health_folder", folder),
    support.Set("health_hex", hex),
  ])
}

/// A read in which the health file holds `hex`.
fn run_with_health_hex(hex: String) -> Outcome {
  file_in(support.health_folder, hex)
}

/// A read in which the health file of the folder `folder` holds the record of
/// `report`.
fn gives_in(folder: String, report: health_report.Report) -> Outcome {
  file_in(folder, support.record_hex(report))
}

/// A read in which the health file holds the record of `report`.
fn gives(report: health_report.Report) -> Outcome {
  gives_in(support.health_folder, report)
}

/// The first report with a supervision tree.
fn with_a_tree() -> health_report.Report {
  health_report.Report(..health_at(1), tree: support.supervision())
}

/// The first report with a supervision tree that differs only in a restart count.
fn with_a_restart() -> health_report.Report {
  health_report.Report(
    ..health_at(1),
    tree: support.supervision_with_a_restart(),
  )
}

/// A report with the sequence number `seq` and the uptime that goes with it.
fn health_at(seq: Int) -> health_report.Report {
  health_report.Report(..support.healthy_health(), seq:, uptime_ms: seq * 5000)
}

/// A read in which the health file is empty.
fn empty_file() -> Outcome {
  run_with_health_hex("")
}

/// A read in which the health file of the folder `folder` holds a record cut
/// short.
fn cut_record_in(folder: String) -> Outcome {
  file_in(
    folder,
    support.hex_of(string.drop_end(support.record_text(health_at(1)), 5)),
  )
}

/// A read in which the health file holds a record cut short.
fn cut_record() -> Outcome {
  cut_record_in(support.health_folder)
}

/// A read in which the health file holds a record with a wrong checksum.
fn bad_checksum() -> Outcome {
  run_with_health_hex(support.hex_of(
    "0000000 " <> string.drop_start(support.record_text(health_at(1)), 8),
  ))
}

const no_file = "no health.rec in 2026-12-05-102458-play-b0ad5aa"

const no_file_in_newer = "no health.rec in 2026-12-05-110112-play-c1d2e3f"

/// A read in which the newest play sitting, the folder `folder`, has no health
/// file.
fn missing_file_in(folder: String) -> Outcome {
  good_run([
    support.Set("health_folder", folder),
    support.Set("health", "missing"),
    support.Set("health_reason", "no health.rec in " <> folder),
    support.Drop("health_hex"),
  ])
}

/// A read in which the newest play sitting has no health file.
fn missing_file() -> Outcome {
  missing_file_in(support.health_folder)
}

/// A run of the state script that ended with a status other than 0.
fn exited_one() -> Outcome {
  Ran(Ok(script.Finished(output: <<"boom\n":utf8>>, status: 1)))
}

const exited_one_reason = "the state script exited with status 1: boom"

/// A run of the state script that the poller ended at its deadline.
fn deadline() -> Outcome {
  Ran(Error(script.DeadlineReached(deadline_ms: 15_000)))
}

const deadline_reason = "the state script did not finish in 15 s"

/// One step of a health row: the clock (`at`, the dashboard's own monotonic
/// time and the only time that is an input), what the poller's read gave, the
/// health section after it, and the machine section and the sequence numbers
/// of the history's samples (oldest first) after it when the row looks at
/// those too.
type Step {
  Step(
    at: Int,
    outcome: Outcome,
    health: Section(Health),
    machine: Option(Section(host_reading.Machine)),
    ring: Option(List(Int)),
  )
}

fn step(at: Int, outcome: Outcome, health: Section(Health)) -> Step {
  Step(at:, outcome:, health:, machine: None, ring: None)
}

/// The step, and the sequence numbers the history holds after it.
fn ringed(step: Step, seqs: List(Int)) -> Step {
  Step(..step, ring: Some(seqs))
}

type HealthRow {
  HealthRow(name: String, steps: List(Step))
}

pub fn a_health_report_goes_stale_only_when_it_stops_changing_and_an_invalid_read_never_moves_that_test() -> Nil {
  use <- owned_test.run(5000)
  let first = health_at(1)
  let second = health_at(2)
  // The sections the script's folder `support.health_folder` gives, and those the
  // newer folder gives.
  let fresh = fn(report, read_ms) {
    Fresh(support.shown_health(report), read_ms)
  }
  let stale = fn(report, read_ms) {
    Stale(support.shown_health(report), host_reading.Unchanged, read_ms)
  }
  let failed = fn(report, reason, read_ms) {
    Stale(
      support.shown_health(report),
      host_reading.ReadFailed(reason),
      read_ms,
    )
  }
  let newer = support.newer_health_folder
  let in_newer = fn(report) { Health(folder: newer, report:) }
  let rows = [
    // The reader's rules, step 1: a cold start. Nothing valid has been read, so
    // there is no report to show, never a zero one.
    HealthRow("a cold start", [
      step(0, empty_file(), Never("the health report is empty")),
      step(2000, missing_file(), Never(no_file)),
      step(4000, cut_record(), Never("not a whole health report")),
      step(6000, gives(first), fresh(first, 6000)),
    ]),
    // Step 2: an invalid read never replaces the shown report.
    HealthRow("an invalid read keeps the good report", [
      step(0, gives(first), fresh(first, 0)),
      step(2000, empty_file(), fresh(first, 0)),
      step(4000, cut_record(), fresh(first, 0)),
      step(6000, bad_checksum(), fresh(first, 0)),
      step(8000, gives(second), fresh(second, 8000)),
    ]),
    // Step 3: a file that stays invalid does not reset the deadline.
    HealthRow("a file that stays invalid", [
      step(0, gives(first), fresh(first, 0)),
      step(5000, empty_file(), fresh(first, 0)),
      step(10_000, cut_record(), fresh(first, 0)),
      step(14_000, missing_file(), fresh(first, 0)),
      step(15_000, empty_file(), stale(first, 0)),
      step(20_000, empty_file(), stale(first, 0)),
      step(30_000, bad_checksum(), stale(first, 0)),
    ]),
    // Step 4: a record read again is not a change, whatever the clock does.
    HealthRow("the same record read again", [
      step(0, gives(first), fresh(first, 0)),
      step(5000, gives(first), fresh(first, 0)),
      step(10_000, gives(first), fresh(first, 0)),
      step(14_000, gives(first), fresh(first, 0)),
      step(15_000, gives(first), stale(first, 0)),
      step(17_000, gives(second), fresh(second, 17_000)),
    ]),
    // Step 5: changed, not risen. A restarted server starts its counters low.
    HealthRow("a counter that falls is a change", [
      step(
        0,
        gives(
          health_report.Report(..first, seq: 100_000, uptime_ms: 500_000_000),
        ),
        fresh(
          health_report.Report(..first, seq: 100_000, uptime_ms: 500_000_000),
          0,
        ),
      ),
      step(
        1000,
        gives(health_report.Report(..first, seq: 1, uptime_ms: 5000)),
        fresh(health_report.Report(..first, seq: 1, uptime_ms: 5000), 1000),
      ),
      step(
        2000,
        gives(health_report.Report(..first, seq: 1, uptime_ms: 4000)),
        fresh(health_report.Report(..first, seq: 1, uptime_ms: 4000), 2000),
      ),
    ]),
    // Step 6: a late write of an older whole record is a change once.
    HealthRow("a late older record", [
      step(0, gives(health_at(7)), fresh(health_at(7), 0)),
      step(2000, gives(health_at(6)), fresh(health_at(6), 2000)),
      step(16_999, gives(health_at(6)), fresh(health_at(6), 2000)),
      step(17_000, gives(health_at(6)), stale(health_at(6), 2000)),
      step(18_000, gives(health_at(8)), fresh(health_at(8), 18_000)),
    ]),
    // The bound's arithmetic: the writes are 5 s apart and the reads 2 s, so a
    // gap of 12 s (one missed write) is still fresh and one of 16 s is not.
    HealthRow("a gap of 12 s between two reports is still fresh", [
      step(0, gives(first), fresh(first, 0)),
      step(10_000, gives(first), fresh(first, 0)),
      step(12_000, gives(second), fresh(second, 12_000)),
    ]),
    HealthRow("a gap of 16 s shows stale and the next change fresh", [
      step(0, gives(first), fresh(first, 0)),
      step(14_000, gives(first), fresh(first, 0)),
      step(16_000, gives(first), stale(first, 0)),
      step(18_000, gives(second), fresh(second, 18_000)),
    ]),
    // Any field that differs is a change, not only `seq` and `uptime_ms`.
    HealthRow("memory alone or the generation alone is a change", [
      step(0, gives(first), fresh(first, 0)),
      step(
        2000,
        gives(
          health_report.Report(..first, memory_bytes: first.memory_bytes + 1),
        ),
        fresh(
          health_report.Report(..first, memory_bytes: first.memory_bytes + 1),
          2000,
        ),
      ),
      step(
        4000,
        gives(health_report.Report(..first, generation: first.generation + 1)),
        fresh(
          health_report.Report(..first, generation: first.generation + 1),
          4000,
        ),
      ),
    ]),
    // The tree is part of the report: two reads that differ only in a restart count are a
    // change, and two equal reads, tree included, go stale at the stale rule.
    HealthRow("a restart count alone is a change", [
      step(0, gives(with_a_tree()), fresh(with_a_tree(), 0)),
      step(2000, gives(with_a_restart()), fresh(with_a_restart(), 2000)),
      step(
        2000 + host_reading.health_stale_after_ms - 1,
        gives(with_a_restart()),
        fresh(with_a_restart(), 2000),
      ),
      step(
        2000 + host_reading.health_stale_after_ms,
        gives(with_a_restart()),
        stale(with_a_restart(), 2000),
      ),
    ]),
    HealthRow("two equal reads with a tree are stale at the stale rule", [
      step(0, gives(with_a_tree()), fresh(with_a_tree(), 0)),
      step(
        host_reading.health_stale_after_ms - 1,
        gives(with_a_tree()),
        fresh(with_a_tree(), 0),
      ),
      step(
        host_reading.health_stale_after_ms,
        gives(with_a_tree()),
        stale(with_a_tree(), 0),
      ),
    ]),
    // A read still running: the health report has its own bound, the other
    // facts the 6 s one.
    HealthRow("a read still running", [
      step(0, gives(first), fresh(first, 0)),
      Step(
        at: 6000,
        outcome: Waiting,
        health: fresh(first, 0),
        machine: Some(Stale(MachineUp, host_reading.NoNewReading, 0)),
        ring: None,
      ),
      Step(
        at: 15_000,
        outcome: Waiting,
        health: stale(first, 0),
        machine: Some(Stale(MachineUp, host_reading.NoNewReading, 0)),
        ring: None,
      ),
    ]),
    // A failed run of the whole script is the same failure for every card.
    HealthRow("a failed run after a good report", [
      step(0, gives(first), fresh(first, 0)),
      step(3000, exited_one(), failed(first, exited_one_reason, 0)),
      step(5000, deadline(), failed(first, deadline_reason, 0)),
      step(7000, gives(first), fresh(first, 0)),
    ]),
    HealthRow("a failed run before any report", [
      step(0, exited_one(), Never(exited_one_reason)),
    ]),
    // The issue's decision: a newer folder with no readable report shows no
    // report at once, never the older folder's report, and keeps showing why
    // while the newer file stays invalid. Its first good report is a change.
    HealthRow("a newer folder with no report shows no report, never the older", [
      step(0, gives(first), fresh(first, 0)),
      step(4000, missing_file_in(newer), Never(no_file_in_newer)),
      step(15_000, missing_file_in(newer), Never(no_file_in_newer)),
      step(20_000, cut_record_in(newer), Never("not a whole health report")),
      step(22_000, gives_in(newer, second), Fresh(in_newer(second), 22_000)),
      // From then on the newer folder's rule is the same folder's rule.
      step(24_000, cut_record_in(newer), Fresh(in_newer(second), 22_000)),
      step(
        37_000,
        missing_file_in(newer),
        Stale(in_newer(second), host_reading.Unchanged, 22_000),
      ),
    ]),
    // The script names no folder when there is no play sitting folder, so the
    // shown report is no one's current report.
    HealthRow("a read that names no folder shows no report", [
      step(0, gives(first), fresh(first, 0)),
      step(4000, good_run(no_sitting_folder), Never("no play sitting folder")),
    ]),
    // A failed run stales the card; the next good run must not turn the old
    // folder's report fresh again when it finds a newer folder with no report.
    HealthRow(
      "a stale report is not made fresh by a newer folder with no report",
      [
        step(0, gives(first), fresh(first, 0)),
        step(3000, exited_one(), failed(first, exited_one_reason, 0)),
        step(5000, missing_file_in(newer), Never(no_file_in_newer)),
      ],
    ),
    // The same folder keeps the rule of the report staying: after a failed run an
    // invalid read from it is judged by the 15 s bound again.
    HealthRow(
      "after a failed run an invalid read from the same folder is judged by the bound",
      [
        step(0, gives(first), fresh(first, 0)),
        step(3000, exited_one(), failed(first, exited_one_reason, 0)),
        step(5000, missing_file(), fresh(first, 0)),
        step(15_000, missing_file(), stale(first, 0)),
      ],
    ),
    // A report that is the same bytes but from another folder is another
    // sitting's report, a change.
    HealthRow("the same report from a newer folder is a change", [
      step(0, gives(first), fresh(first, 0)),
      step(4000, gives_in(newer, first), Fresh(in_newer(first), 4000)),
    ]),
    // The history: a changed report is added once, an unchanged one is not, a
    // read that fails or is still running leaves it as it was, a report older
    // than the newest of its folder is a change of the section and no sample,
    // and the same report from a newer folder is a sample of its own.
    HealthRow("the history holds each changed report once", [
      ringed(step(0, gives(first), fresh(first, 0)), [1]),
      ringed(step(2000, gives(first), fresh(first, 0)), [1]),
      ringed(step(4000, empty_file(), fresh(first, 0)), [1]),
      ringed(step(6000, gives(second), fresh(second, 6000)), [1, 2]),
      ringed(step(8000, exited_one(), failed(second, exited_one_reason, 6000)), [
        1,
        2,
      ]),
      Step(
        at: 9000,
        outcome: Waiting,
        health: failed(second, exited_one_reason, 6000),
        machine: None,
        ring: Some([1, 2]),
      ),
      ringed(step(10_000, gives(second), fresh(second, 6000)), [1, 2]),
      ringed(step(12_000, gives(first), fresh(first, 12_000)), [1, 2]),
      ringed(
        step(14_000, gives_in(newer, first), Fresh(in_newer(first), 14_000)),
        [1, 2, 1],
      ),
    ]),
  ]
  list.each(rows, fn(row) {
    // Fold the steps through the real path: the text of the script's run, parsed
    // and merged into the reading the step before left.
    list.fold(row.steps, None, fn(previous, step) {
      let reading =
        host_reading.after_read(
          previous:,
          outcome: step.outcome,
          now_ms: step.at,
        )
      let assert Some(current) = reading
        as { row.name <> ": a reading at " <> int.to_string(step.at) }
      assert current.health == step.health
        as { row.name <> ": health at " <> int.to_string(step.at) }
      case step.machine {
        Some(machine) -> {
          assert current.machine == machine
            as { row.name <> ": machine at " <> int.to_string(step.at) }
        }
        None -> Nil
      }
      case step.ring {
        Some(seqs) -> {
          assert support.seqs(current.history) == seqs
            as { row.name <> ": history at " <> int.to_string(step.at) }
        }
        None -> Nil
      }
      reading
    })
  })
}

/// One step of a bots row: the clock, what the poller's read gave, the bots
/// section after it, and the read time the other facts must show when the row
/// looks at them (the machine and the live lock are fresh as of that read).
type BotsStep {
  BotsStep(
    at: Int,
    outcome: Outcome,
    bots: Section(Bots),
    others_read_ms: Option(Int),
  )
}

type BotsRow {
  BotsRow(name: String, steps: List(BotsStep))
}

/// A good read whose soak lines are the healthy ones with `changes`.
fn soak_read(changes: List(support.Change)) -> Outcome {
  good_run(changes)
}

pub fn a_failed_or_unreadable_soak_read_keeps_the_last_run_stale_with_its_reason_and_a_first_read_says_why_test() -> Nil {
  use <- owned_test.run(5000)
  let bots = support.healthy_bots()
  let fresh = fn(read_ms) { Fresh(bots, read_ms) }
  let failed = fn(reason, read_ms) {
    Stale(bots, host_reading.ReadFailed(reason), read_ms)
  }
  let unreadable = fn(reason) {
    soak_read(
      support.soak_is("unreadable", [support.Set("soak_reason", reason)]),
    )
  }
  let no_soak_line = "the report has no soak line"
  let no_clock = "the report has no soak_now line"
  let listing = "the soak folder could not be listed"
  let at = fn(at, outcome, bots, others_read_ms) {
    BotsStep(at:, outcome:, bots:, others_read_ms:)
  }
  let rows = [
    // A failed run of the whole script is the failure of every fact, the bots too.
    BotsRow("a failed whole read keeps the last run, stale with the reason", [
      at(0, good_run([]), fresh(0), Some(0)),
      at(3000, exited_one(), failed(exited_one_reason, 0), None),
      at(5000, deadline(), failed(deadline_reason, 0), None),
      at(7000, good_run([]), fresh(7000), Some(7000)),
    ]),
    // The script's own word: only the bots fact goes stale, the others read on.
    BotsRow("soak=unreadable stales the bots fact and no other", [
      at(0, good_run([]), fresh(0), Some(0)),
      at(2000, unreadable(listing), failed(listing, 0), Some(2000)),
      at(4000, unreadable(listing), failed(listing, 0), Some(4000)),
      at(6000, good_run([]), fresh(6000), Some(6000)),
    ]),
    BotsRow("a report with no soak line, from an older script", [
      at(0, good_run([]), fresh(0), Some(0)),
      at(
        2000,
        soak_read(support.soak_dropped()),
        failed(no_soak_line, 0),
        Some(2000),
      ),
    ]),
    BotsRow("a read soak that lacks a key the rule needs", [
      at(0, good_run([]), fresh(0), Some(0)),
      at(
        2000,
        soak_read([support.Drop("soak_now")]),
        failed(no_clock, 0),
        Some(2000),
      ),
      at(
        4000,
        soak_read([support.Drop("soak_lock")]),
        failed("the report has no soak_lock line", 0),
        Some(4000),
      ),
    ]),
    // Nothing valid was ever read: no run to show, the reason in words.
    BotsRow("a first read that failed", [
      at(0, exited_one(), Never(exited_one_reason), None),
      at(2000, deadline(), Never(deadline_reason), None),
      at(4000, good_run([]), fresh(4000), Some(4000)),
    ]),
    BotsRow("a first read with soak=unreadable says why", [
      at(0, unreadable(listing), Never(listing), Some(0)),
    ]),
    BotsRow("a first read from an older script says there is no soak line", [
      at(0, soak_read(support.soak_dropped()), Never(no_soak_line), Some(0)),
    ]),
    BotsRow("a read still running changes nothing for a bots fact never read", [
      at(0, exited_one(), Never(exited_one_reason), None),
      at(2000, Waiting, Never(exited_one_reason), None),
    ]),
    BotsRow("a host with no soak folder is a reading, not a failure", [
      at(
        0,
        soak_read(support.soak_is("missing", [])),
        Fresh(soak_reading.NoSoak, 0),
        Some(0),
      ),
      at(
        2000,
        unreadable(listing),
        Stale(soak_reading.NoSoak, host_reading.ReadFailed(listing), 0),
        Some(2000),
      ),
    ]),
    // The 6 s rule of every fact but the health report holds for the bots.
    BotsRow("a read still running ages the bots fact like the others", [
      at(0, good_run([]), fresh(0), Some(0)),
      at(5999, Waiting, fresh(0), None),
      at(6000, Waiting, Stale(bots, host_reading.NoNewReading, 0), None),
      at(8000, good_run([]), fresh(8000), Some(8000)),
    ]),
  ]
  list.each(rows, fn(row) {
    list.fold(row.steps, None, fn(previous, step) {
      let reading =
        host_reading.after_read(
          previous:,
          outcome: step.outcome,
          now_ms: step.at,
        )
      let label = row.name <> " at " <> int.to_string(step.at)
      let assert Some(current) = reading as { label <> ": a reading" }
      assert current.bots == step.bots as { label <> ": the bots fact" }
      case step.others_read_ms {
        Some(read_ms) -> {
          assert current.machine == Fresh(MachineUp, read_ms)
            as { label <> ": the machine fact" }
          assert current.live_lock == Fresh(LiveLockFree, read_ms)
            as { label <> ": the live lock fact" }
        }
        None -> Nil
      }
      reading
    })
  })
}
