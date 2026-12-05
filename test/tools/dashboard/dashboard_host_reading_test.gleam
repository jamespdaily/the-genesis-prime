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
  type Outcome, type Report, type Section, Database, Fresh, LiveLockClient,
  LiveLockFree, LiveLockGone, LiveLockOwnerless, LiveLockRun, MachineDown,
  MachineUp, Never, Ran, Report, Server, Stale, UpdateLockFree, UpdateLockGone,
  UpdateLockOwnerless, UpdateLockRun, Updater, Waiting,
}
import tools/dashboard/script
import tools/owned_test

/// What `healthy_lines` read must give, written out.
fn healthy_report() -> Report {
  Report(
    machine: Ok(MachineUp),
    server: Ok(Server(
      state: host_reading.ContainerRunning,
      revision: Some("9d2015a0"),
      address: Some("192.168.1.5"),
    )),
    connections: Ok(0),
    database: Ok(Database(state: host_reading.ContainerRunning, ready: True)),
    updater: Ok(Updater(
      held: False,
      lock: UpdateLockFree,
      last_line: support.last_line,
    )),
    live_lock: Ok(LiveLockFree),
    health: Ok(support.healthy_health()),
  )
}

/// The lines of a report whose machine is down, with no container line and no
/// health line.
fn machine_down_lines() -> List(#(String, String)) {
  [
    #("machine", "down"),
    #("held", "no"),
    #("update_lock", "free"),
    #("live_lock", "free"),
    #("updater_last_line", support.last_line),
  ]
}

fn unreadable(reason: String) -> Result(a, host_reading.Unreadable) {
  Error(host_reading.Unreadable(reason))
}

type ReadRow {
  ReadRow(name: String, lines: List(#(String, String)), expected: Report)
}

pub fn a_report_gives_each_section_its_state_test() -> Nil {
  use <- owned_test.run(5000)
  let healthy = healthy_report()
  let down = "the Podman machine is down"
  let server = fn(state, revision, address) {
    Ok(Server(state:, revision:, address:))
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
        health: unreadable("the report has no health line"),
      ),
    ),
    ReadRow(
      "the server is stopping",
      support.changed([support.Set("server", "stopping")]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerStopping, labels.0, labels.1),
      ),
    ),
    ReadRow(
      "the server has exited",
      support.changed([support.Set("server", "exited")]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerExited, labels.0, labels.1),
      ),
    ),
    ReadRow(
      "the server is created",
      support.changed([support.Set("server", "created")]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerCreated, labels.0, labels.1),
      ),
    ),
    ReadRow(
      "the server is missing and prints no labels",
      support.changed([
        support.Set("server", "missing"),
        support.Drop("server_revision"),
        support.Drop("server_address"),
      ]),
      Report(
        ..healthy,
        server: server(host_reading.ContainerMissing, None, None),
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
        server: server(host_reading.ContainerRunning, None, None),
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
      Report(..healthy, health: Ok(first_report)),
    ),
    ReadRow(
      "an empty health file",
      with_health_hex(""),
      Report(..healthy, health: unreadable("the health report is empty")),
    ),
    ReadRow(
      "a cut record",
      with_health_hex(support.hex_of(string.drop_end(record, 5))),
      Report(..healthy, health: unreadable(not_whole)),
    ),
    ReadRow(
      "a record with a flipped checksum digit",
      with_health_hex(support.hex_of(flipped)),
      Report(..healthy, health: unreadable(not_whole)),
    ),
    ReadRow(
      "hex of odd length",
      with_health_hex("abc"),
      Report(
        ..healthy,
        health: unreadable(
          "the health report's hex has an odd number of digits",
        ),
      ),
    ),
    ReadRow(
      "hex with a character that is not a hex digit",
      with_health_hex("0g"),
      Report(
        ..healthy,
        health: unreadable(
          "the health report's hex holds a character that is not a hex digit",
        ),
      ),
    ),
    ReadRow(
      "bytes that are not text",
      with_health_hex("ff"),
      Report(..healthy, health: unreadable("the health report is not text")),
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
        health: unreadable("no health.rec in " <> support.health_folder),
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
        health: unreadable(
          "health.rec in " <> support.health_folder <> " could not be read",
        ),
      ),
    ),
    ReadRow(
      "a read health file with no hex line",
      support.changed([support.Drop("health_hex")]),
      Report(..healthy, health: unreadable("the report has no health_hex line")),
    ),
    ReadRow(
      "a health word the dashboard does not know",
      support.changed([support.Set("health", "weird")]),
      Report(..healthy, health: unreadable("the health is \"weird\"")),
    ),
    ReadRow(
      "a report from an older script has no health line",
      support.changed([
        support.Drop("health"),
        support.Drop("health_folder"),
        support.Drop("health_hex"),
      ]),
      Report(..healthy, health: unreadable("the report has no health line")),
    ),
  ]
  list.each(rows, fn(row) {
    assert host_reading.parse(support.text(row.lines)) == Ok(row.expected)
      as row.name
  })
}

/// The whole text of a good state script run (status 0) whose health file holds
/// `hex`, as the poller hands it over.
fn run_with_health_hex(hex: String) -> Outcome {
  Ran(
    Ok(script.Finished(
      output: support.text(support.changed([support.Set("health_hex", hex)])),
      status: 0,
    )),
  )
}

/// A read in which the health file holds the record of `report`.
fn gives(report: health_report.Report) -> Outcome {
  run_with_health_hex(support.record_hex(report))
}

/// A report with the sequence number `seq` and the uptime that goes with it.
fn health_at(seq: Int) -> health_report.Report {
  health_report.Report(..support.healthy_health(), seq:, uptime_ms: seq * 5000)
}

/// A read in which the health file is empty.
fn empty_file() -> Outcome {
  run_with_health_hex("")
}

/// A read in which the health file holds a record cut short.
fn cut_record() -> Outcome {
  run_with_health_hex(
    support.hex_of(string.drop_end(support.record_text(health_at(1)), 5)),
  )
}

/// A read in which the health file holds a record with a wrong checksum.
fn bad_checksum() -> Outcome {
  run_with_health_hex(support.hex_of(
    "0000000 " <> string.drop_start(support.record_text(health_at(1)), 8),
  ))
}

const no_file = "no health.rec in 2026-12-05-102458-play-b0ad5aa"

/// A read in which the newest play sitting has no health file.
fn missing_file() -> Outcome {
  Ran(
    Ok(script.Finished(
      output: support.text(
        support.changed([
          support.Set("health", "missing"),
          support.Set("health_reason", no_file),
          support.Drop("health_hex"),
        ]),
      ),
      status: 0,
    )),
  )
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
/// health section after it, and the machine section after it when the row
/// looks at that too.
type Step {
  Step(
    at: Int,
    outcome: Outcome,
    health: Section(health_report.Report),
    machine: Option(Section(host_reading.Machine)),
  )
}

fn step(
  at: Int,
  outcome: Outcome,
  health: Section(health_report.Report),
) -> Step {
  Step(at:, outcome:, health:, machine: None)
}

type HealthRow {
  HealthRow(name: String, steps: List(Step))
}

pub fn a_health_report_goes_stale_only_when_it_stops_changing_and_an_invalid_read_never_moves_that_test() -> Nil {
  use <- owned_test.run(5000)
  let first = health_at(1)
  let second = health_at(2)
  let stale = fn(report, read_ms) {
    Stale(report, host_reading.Unchanged, read_ms)
  }
  let rows = [
    // The reader's rules, step 1: a cold start. Nothing valid has been read, so
    // there is no report to show, never a zero one.
    HealthRow("a cold start", [
      step(0, empty_file(), Never("the health report is empty")),
      step(2000, missing_file(), Never(no_file)),
      step(4000, cut_record(), Never("not a whole health report")),
      step(6000, gives(first), Fresh(first, 6000)),
    ]),
    // Step 2: an invalid read never replaces the shown report.
    HealthRow("an invalid read keeps the good report", [
      step(0, gives(first), Fresh(first, 0)),
      step(2000, empty_file(), Fresh(first, 0)),
      step(4000, cut_record(), Fresh(first, 0)),
      step(6000, bad_checksum(), Fresh(first, 0)),
      step(8000, gives(second), Fresh(second, 8000)),
    ]),
    // Step 3: a file that stays invalid does not reset the deadline.
    HealthRow("a file that stays invalid", [
      step(0, gives(first), Fresh(first, 0)),
      step(5000, empty_file(), Fresh(first, 0)),
      step(10_000, cut_record(), Fresh(first, 0)),
      step(14_000, missing_file(), Fresh(first, 0)),
      step(15_000, empty_file(), stale(first, 0)),
      step(20_000, empty_file(), stale(first, 0)),
      step(30_000, bad_checksum(), stale(first, 0)),
    ]),
    // Step 4: a record read again is not a change, whatever the clock does.
    HealthRow("the same record read again", [
      step(0, gives(first), Fresh(first, 0)),
      step(5000, gives(first), Fresh(first, 0)),
      step(10_000, gives(first), Fresh(first, 0)),
      step(14_000, gives(first), Fresh(first, 0)),
      step(15_000, gives(first), stale(first, 0)),
      step(17_000, gives(second), Fresh(second, 17_000)),
    ]),
    // Step 5: changed, not risen. A restarted server starts its counters low.
    HealthRow("a counter that falls is a change", [
      step(
        0,
        gives(
          health_report.Report(..first, seq: 100_000, uptime_ms: 500_000_000),
        ),
        Fresh(
          health_report.Report(..first, seq: 100_000, uptime_ms: 500_000_000),
          0,
        ),
      ),
      step(
        1000,
        gives(health_report.Report(..first, seq: 1, uptime_ms: 5000)),
        Fresh(health_report.Report(..first, seq: 1, uptime_ms: 5000), 1000),
      ),
      step(
        2000,
        gives(health_report.Report(..first, seq: 1, uptime_ms: 4000)),
        Fresh(health_report.Report(..first, seq: 1, uptime_ms: 4000), 2000),
      ),
    ]),
    // Step 6: a late write of an older whole record is a change once.
    HealthRow("a late older record", [
      step(0, gives(health_at(7)), Fresh(health_at(7), 0)),
      step(2000, gives(health_at(6)), Fresh(health_at(6), 2000)),
      step(16_999, gives(health_at(6)), Fresh(health_at(6), 2000)),
      step(17_000, gives(health_at(6)), stale(health_at(6), 2000)),
      step(18_000, gives(health_at(8)), Fresh(health_at(8), 18_000)),
    ]),
    // The bound's arithmetic: the writes are 5 s apart and the reads 2 s, so a
    // gap of 12 s (one missed write) is still fresh and one of 16 s is not.
    HealthRow("a gap of 12 s between two reports is still fresh", [
      step(0, gives(first), Fresh(first, 0)),
      step(10_000, gives(first), Fresh(first, 0)),
      step(12_000, gives(second), Fresh(second, 12_000)),
    ]),
    HealthRow("a gap of 16 s shows stale and the next change fresh", [
      step(0, gives(first), Fresh(first, 0)),
      step(14_000, gives(first), Fresh(first, 0)),
      step(16_000, gives(first), stale(first, 0)),
      step(18_000, gives(second), Fresh(second, 18_000)),
    ]),
    // Any field that differs is a change, not only `seq` and `uptime_ms`.
    HealthRow("memory alone or the generation alone is a change", [
      step(0, gives(first), Fresh(first, 0)),
      step(
        2000,
        gives(
          health_report.Report(..first, memory_bytes: first.memory_bytes + 1),
        ),
        Fresh(
          health_report.Report(..first, memory_bytes: first.memory_bytes + 1),
          2000,
        ),
      ),
      step(
        4000,
        gives(health_report.Report(..first, generation: first.generation + 1)),
        Fresh(
          health_report.Report(..first, generation: first.generation + 1),
          4000,
        ),
      ),
    ]),
    // A read still running: the health report has its own bound, the other
    // facts the 6 s one.
    HealthRow("a read still running", [
      step(0, gives(first), Fresh(first, 0)),
      Step(
        at: 6000,
        outcome: Waiting,
        health: Fresh(first, 0),
        machine: Some(Stale(MachineUp, host_reading.NoNewReading, 0)),
      ),
      Step(
        at: 15_000,
        outcome: Waiting,
        health: stale(first, 0),
        machine: Some(Stale(MachineUp, host_reading.NoNewReading, 0)),
      ),
    ]),
    // A failed run of the whole script is the same failure for every card.
    HealthRow("a failed run after a good report", [
      step(0, gives(first), Fresh(first, 0)),
      step(
        3000,
        exited_one(),
        Stale(first, host_reading.ReadFailed(exited_one_reason), 0),
      ),
      step(
        5000,
        deadline(),
        Stale(first, host_reading.ReadFailed(deadline_reason), 0),
      ),
      step(7000, gives(first), Fresh(first, 0)),
    ]),
    HealthRow("a failed run before any report", [
      step(0, exited_one(), Never(exited_one_reason)),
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
      reading
    })
  })
}
