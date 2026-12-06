//// The monitor page's status word and its problems in plain words, one pure
//// judgement of a reading as of its own `composed_ms`. Expected values are the
//// issue's table: the first class that matches sets the word (Down before
//// Needs a look before Up), every matching row adds its one sentence, and the
//// Down rows are listed first. The thresholds (the 0.90 and 0.80 busy shares,
//// one log line) are guesses, written out in the rows.

import genesis_prime/platform/health/report as health_report
import genesis_prime/platform/health/tree.{type Tree, Counted}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/history.{type History, History, Sample, Segment}
import tools/dashboard/host_reading.{
  type Reading, type Section, Database, Fresh, LiveLockGone, MachineUp, Never,
  Reading, Server, Stale, UpdateLockGone, UpdateLockRun, Updater,
}
import tools/dashboard/monitor_status.{Down, NeedsALook, Up, Verdict}
import tools/dashboard/script
import tools/owned_test

/// Everything healthy, read at 10 s.
fn healthy() -> Reading {
  support.fresh(10_000)
}

/// The reading the poller builds when a healthy read at 10 s is followed by a
/// read at 40 s whose machine does not answer: the script prints no server,
/// database or connection line, so those three keep their old values as stale
/// (`host_reading.after_read`, not values written by hand).
fn after_the_machine_went_down() -> Reading {
  let read = fn(previous: Option(Reading), changes: List(support.Change), at) {
    host_reading.after_read(
      previous:,
      outcome: host_reading.Ran(
        Ok(script.Finished(
          output: support.text(support.changed(changes)),
          status: 0,
        )),
      ),
      now_ms: at,
    )
  }
  let assert Some(first) = read(None, [], 10_000)
  let assert Some(down) =
    read(
      Some(first),
      [
        support.Set("machine", "down"),
        support.Drop("server"),
        support.Drop("server_revision"),
        support.Drop("server_address"),
        support.Drop("database"),
        support.Drop("database_ready"),
        support.Drop("game_connections"),
      ],
      40_000,
    )
  down
}

/// The store restarted once and the writers not at all: the shortest tree with
/// a restart.
fn store_restarted_once() -> Option(Tree) {
  Some(
    dict.from_list([
      #(tree.Store, Some(Counted(active: 2, restarts: 1))),
      #(tree.Writers, Some(Counted(active: 1, restarts: 0))),
    ]),
  )
}

/// A fact whose last read failed at 8 s.
fn failed(value: a, reason: String) -> Section(a) {
  Stale(value, host_reading.ReadFailed(reason), 8000)
}

/// A fact whose last read was at `read_ms` and which no new read has refreshed.
fn late(value: a, read_ms: Int) -> Section(a) {
  Stale(value, host_reading.NoNewReading, read_ms)
}

fn server_in(state: host_reading.ContainerState) -> host_reading.Server {
  Server(
    state:,
    revision: Some("9d2015a0"),
    address: Some("192.168.1.5"),
    ready: state == host_reading.ContainerRunning,
  )
}

fn database_in(
  state: host_reading.ContainerState,
  ready: Bool,
) -> host_reading.Database {
  Database(state:, ready:)
}

/// A sample of the one folder `a`, with the values the row cares about.
fn sample(
  at at: Int,
  seq seq: Int,
  busy busy: Option(Float),
  log log: Option(health_report.Counts),
  uptime uptime_ms: Int,
) -> history.Sample {
  Sample(
    at_ms: at,
    generation: 1,
    seq:,
    uptime_ms:,
    busy_share: busy,
    memory_bytes: 1000,
    processes: 100,
    log:,
  )
}

fn ring(samples: List(history.Sample)) -> History {
  History(segments: [Segment(folder: "a", generation: 1, samples:)])
}

fn counts(
  warning: Int,
  error: Int,
  critical_or_worse: Int,
) -> Option(health_report.Counts) {
  Some(health_report.Counts(warning:, error:, critical_or_worse:))
}

/// Twelve samples 5 s apart, the newest at 100 s, with the busy share of the
/// newest and of the eleven before it, and no log counts.
fn busy_ring(newest newest: Float, before before: Float) -> History {
  int.range(from: 11, to: -1, with: [], run: fn(samples, index) {
    [
      sample(
        at: 45_000 + index * 5000,
        seq: index + 1,
        busy: Some(case index == 11 {
          True -> newest
          False -> before
        }),
        log: None,
        uptime: 10_000_000 + index * 5000,
      ),
      ..samples
    ]
  })
  |> ring
}

type Row {
  Row(
    name: String,
    reading: Reading,
    word: monitor_status.Word,
    problems: List(String),
  )
}

pub fn the_status_word_and_each_problem_follow_the_table_test() -> Nil {
  use <- owned_test.run(5000)
  let report_at_100s =
    Reading(..support.fresh(100_000), history: busy_ring(0.9, 0.8))
  let rows = [
    Row("nothing wrong is Up", healthy(), Up, []),
    // D1: the machine does not answer. Its facts below it are unknown, so the
    // server, the connections and the database are not listed, whatever the
    // last good read held and however long ago it was.
    Row(
      "D1 the machine does not answer, and hides D2, D3, the unread rows and the stale health",
      after_the_machine_went_down(),
      Down,
      [
        "The Podman machine does not answer.",
        // The fixture's log counts, held in the history from the first read: they
        // are what the server logged before, not a read the machine failed.
        "1 error or worse log line in the last 1 min.",
        "3 warning log lines in the last 1 min.",
      ],
    ),
    // D2: the play server is not running, in the words of each state.
    Row(
      "D2 the play server has exited",
      Reading(
        ..healthy(),
        server: Fresh(server_in(host_reading.ContainerExited), 10_000),
      ),
      Down,
      ["The play server is exited."],
    ),
    Row(
      "D2 the play server is missing",
      Reading(
        ..healthy(),
        server: Fresh(server_in(host_reading.ContainerMissing), 10_000),
      ),
      Down,
      ["The play server is missing."],
    ),
    Row(
      "D2 the play server is stopping",
      Reading(
        ..healthy(),
        server: Fresh(server_in(host_reading.ContainerStopping), 10_000),
      ),
      Down,
      ["The play server is stopping."],
    ),
    Row(
      "D2 the play server is created",
      Reading(
        ..healthy(),
        server: Fresh(server_in(host_reading.ContainerCreated), 10_000),
      ),
      Down,
      ["The play server is created."],
    ),
    Row(
      "D2 a held server adds its sentence",
      Reading(
        ..healthy(),
        server: Fresh(server_in(host_reading.ContainerExited), 10_000),
        updater: Fresh(
          Updater(
            held: True,
            lock: host_reading.UpdateLockFree,
            last_line: support.last_line,
          ),
          10_000,
        ),
      ),
      Down,
      ["The play server is exited. The updater holds the service on purpose."],
    ),
    Row(
      "D2 a server that is not running adds no L3 for a health report that stopped changing",
      Reading(
        ..support.fresh(40_000),
        server: Fresh(server_in(host_reading.ContainerExited), 40_000),
        health: Stale(
          support.shown_health(support.healthy_health()),
          host_reading.Unchanged,
          10_000,
        ),
      ),
      Down,
      ["The play server is exited."],
    ),
    // D3: the play database is not running.
    Row(
      "D3 the play database is exited",
      Reading(
        ..healthy(),
        database: Fresh(
          database_in(host_reading.ContainerExited, False),
          10_000,
        ),
      ),
      Down,
      ["The play database is exited."],
    ),
    // L1: the database runs and does not accept a connection.
    Row(
      "L1 the play database runs and does not accept a connection",
      Reading(
        ..healthy(),
        database: Fresh(
          database_in(host_reading.ContainerRunning, False),
          10_000,
        ),
      ),
      NeedsALook,
      ["The play database runs but does not accept a connection."],
    ),
    // L2: no health report while the server runs.
    Row(
      "L2 no health report",
      Reading(
        ..healthy(),
        health: Never("no health.rec in 2026-12-05-102458-play-b0ad5aa"),
      ),
      NeedsALook,
      ["No health report: no health.rec in 2026-12-05-102458-play-b0ad5aa."],
    ),
    // L3: the report stopped changing while the server runs.
    Row(
      "L3 the health report has not changed",
      Reading(
        ..support.fresh(20_000),
        health: Stale(
          support.shown_health(support.healthy_health()),
          host_reading.Unchanged,
          0,
        ),
      ),
      NeedsALook,
      ["The health report has not changed for 20 s."],
    ),
    // L4: a fact that could not be read, one sentence for each fact.
    Row(
      "L4 the machine could not be read",
      Reading(..healthy(), machine: failed(MachineUp, "boom")),
      NeedsALook,
      ["The Podman machine could not be read: boom."],
    ),
    Row(
      "L4 the play server could not be read",
      Reading(..healthy(), server: failed(support.running_server(), "boom")),
      NeedsALook,
      ["The play server could not be read: boom."],
    ),
    Row(
      "L4 the game connections could not be read",
      Reading(..healthy(), connections: failed(0, "lsof is not there")),
      NeedsALook,
      ["The game connections could not be read: lsof is not there."],
    ),
    Row(
      "L4 the play database could not be read",
      Reading(..healthy(), database: failed(support.ready_database(), "boom")),
      NeedsALook,
      ["The play database could not be read: boom."],
    ),
    Row(
      "L4 the health report could not be read",
      Reading(
        ..healthy(),
        health: failed(support.shown_health(support.healthy_health()), "boom"),
      ),
      NeedsALook,
      ["The health report could not be read: boom."],
    ),
    Row(
      "L4 a fact never read says the same",
      Reading(..healthy(), connections: Never("lsof is not there")),
      NeedsALook,
      ["The game connections could not be read: lsof is not there."],
    ),
    // L5: no new read for too long, once whatever the facts.
    Row(
      "L5 the last read ended long ago, said once for two facts",
      Reading(
        ..support.fresh(11_000),
        machine: late(MachineUp, 4000),
        server: late(support.running_server(), 5000),
      ),
      NeedsALook,
      ["The last read ended 7 s ago."],
    ),
    // L6: a supervisor restarted.
    Row(
      "L6 a supervisor restarted",
      Reading(
        ..healthy(),
        health: support.health_with_tree(support.supervision_with_a_restart()),
      ),
      NeedsALook,
      ["Creatures restarted 2 times since the sampler began."],
    ),
    Row(
      "L6 one restart is one time",
      Reading(
        ..healthy(),
        health: support.health_with_tree(store_restarted_once()),
      ),
      NeedsALook,
      ["Store restarted 1 time since the sampler began."],
    ),
    Row(
      "a supervision tree with no restart is not a problem",
      Reading(
        ..healthy(),
        health: support.health_with_tree(support.supervision()),
      ),
      Up,
      [],
    ),
    // L7 and L8: the log counts rose in the window.
    Row(
      "L7 error and critical lines are counted together",
      Reading(
        ..healthy(),
        history: ring([
          sample(
            at: 10_000,
            seq: 1,
            busy: None,
            log: counts(0, 2, 1),
            uptime: 10_000,
          ),
        ]),
      ),
      NeedsALook,
      ["3 error or worse log lines in the last 10 s."],
    ),
    Row(
      "L7 one line is one line",
      Reading(
        ..healthy(),
        history: ring([
          sample(
            at: 10_000,
            seq: 1,
            busy: None,
            log: counts(0, 0, 1),
            uptime: 10_000,
          ),
        ]),
      ),
      NeedsALook,
      ["1 error or worse log line in the last 10 s."],
    ),
    Row(
      "L8 warnings alone",
      Reading(
        ..healthy(),
        history: ring([
          sample(
            at: 10_000,
            seq: 1,
            busy: None,
            log: counts(2, 0, 0),
            uptime: 10_000,
          ),
        ]),
      ),
      NeedsALook,
      ["2 warning log lines in the last 10 s."],
    ),
    Row(
      "L7 comes before L8",
      Reading(
        ..healthy(),
        history: ring([
          sample(
            at: 10_000,
            seq: 1,
            busy: None,
            log: counts(4, 1, 0),
            uptime: 10_000,
          ),
        ]),
      ),
      NeedsALook,
      [
        "1 error or worse log line in the last 10 s.",
        "4 warning log lines in the last 10 s.",
      ],
    ),
    Row(
      "no rise is no problem, though the report's own counts are not zero",
      Reading(
        ..healthy(),
        history: ring([
          sample(
            at: 10_000,
            seq: 1,
            busy: None,
            log: counts(0, 0, 0),
            uptime: 10_000,
          ),
        ]),
      ),
      Up,
      [],
    ),
    // L9: busy now and for the last minute.
    Row(
      "L9 newest 0.90 and a mean of 0.81 are busy",
      report_at_100s,
      NeedsALook,
      ["The schedulers are 90 % busy."],
    ),
    Row(
      "L9 newest 0.90 and a mean of 0.799 are not",
      Reading(
        ..support.fresh(100_000),
        history: busy_ring(newest: 0.9, before: 0.79),
      ),
      Up,
      [],
    ),
    Row(
      "L9 a newest share below 0.90 is not",
      Reading(
        ..support.fresh(100_000),
        history: busy_ring(newest: 0.89, before: 0.89),
      ),
      Up,
      [],
    ),
    Row(
      "L9 full load says 100 %",
      Reading(
        ..support.fresh(100_000),
        history: busy_ring(newest: 1.0, before: 1.0),
      ),
      NeedsALook,
      ["The schedulers are 100 % busy."],
    ),
    Row(
      "L9 one sample is its own mean",
      Reading(
        ..support.fresh(100_000),
        history: ring([
          sample(
            at: 100_000,
            seq: 1,
            busy: Some(0.95),
            log: None,
            uptime: 10_000_000,
          ),
        ]),
      ),
      NeedsALook,
      ["The schedulers are 95 % busy."],
    ),
    Row(
      "L9 a newest sample with no busy share says nothing",
      Reading(
        ..support.fresh(100_000),
        history: ring([
          sample(
            at: 95_000,
            seq: 1,
            busy: Some(1.0),
            log: None,
            uptime: 10_000_000,
          ),
          sample(at: 100_000, seq: 2, busy: None, log: None, uptime: 10_005_000),
        ]),
      ),
      Up,
      [],
    ),
    Row(
      "L9 a report that stopped changing says L3 and no load",
      Reading(
        ..support.fresh(100_000),
        health: Stale(
          support.shown_health(support.healthy_health()),
          host_reading.Unchanged,
          70_000,
        ),
        history: busy_ring(newest: 1.0, before: 1.0),
      ),
      NeedsALook,
      ["The health report has not changed for 30 s."],
    ),
    // L10: an update runs, or its lock names a process that is gone.
    Row(
      "L10 an update is running",
      Reading(
        ..healthy(),
        updater: Fresh(
          Updater(
            held: False,
            lock: UpdateLockRun(4242),
            last_line: support.last_line,
          ),
          10_000,
        ),
      ),
      NeedsALook,
      ["An update is running (process 4242)."],
    ),
    Row(
      "L10 the updater's lock names a process that is gone",
      Reading(
        ..healthy(),
        updater: Fresh(
          Updater(
            held: False,
            lock: UpdateLockGone(Some(7)),
            last_line: support.last_line,
          ),
          10_000,
        ),
      ),
      NeedsALook,
      ["The updater's lock names a process that is gone."],
    ),
    Row(
      "a failed Updater read adds nothing",
      Reading(..healthy(), updater: failed(support.idle_updater(), "boom")),
      Up,
      [],
    ),
    // L11: the live lock names a process that is gone.
    Row(
      "L11 the live lock names a process that is gone",
      Reading(
        ..healthy(),
        live_lock: Fresh(
          LiveLockGone(kind: None, pid: Some(5), folder: None),
          10_000,
        ),
      ),
      NeedsALook,
      ["The live lock names a process that is gone."],
    ),
    Row(
      "a failed Live lock read adds nothing",
      Reading(..healthy(), live_lock: failed(host_reading.LiveLockFree, "boom")),
      Up,
      [],
    ),
  ]
  list.each(rows, fn(row) {
    assert monitor_status.judge(reading: row.reading)
      == Verdict(word: row.word, problems: row.problems)
      as row.name
  })
}

pub fn the_restart_sentences_the_overview_flashes_are_the_supervisor_restarts_in_the_problems_test() -> Nil {
  use <- owned_test.run(5000)
  let creatures =
    Reading(
      ..healthy(),
      health: support.health_with_tree(support.supervision_with_a_restart()),
    )
  let store =
    Reading(
      ..healthy(),
      health: support.health_with_tree(store_restarted_once()),
    )

  // The two L6 readings: the list holds exactly the restart sentence, and the
  // verdict's problems hold each sentence of the list.
  assert monitor_status.supervisors_restarted(reading: creatures)
    == ["Creatures restarted 2 times since the sampler began."]
  assert monitor_status.supervisors_restarted(reading: store)
    == ["Store restarted 1 time since the sampler began."]
  list.each([creatures, store], fn(reading) {
    let problems = monitor_status.judge(reading:).problems
    list.each(monitor_status.supervisors_restarted(reading:), fn(sentence) {
      assert list.contains(problems, sentence) as sentence
    })
  })

  // A reading with no restart, and one whose tree has none, give none.
  assert monitor_status.supervisors_restarted(reading: healthy()) == []
  assert monitor_status.supervisors_restarted(
      reading: Reading(
        ..healthy(),
        health: support.health_with_tree(support.supervision()),
      ),
    )
    == []

  // A problem of another kind is not in the list: a log rise beside a restart
  // is a problem of the verdict and not a restart sentence.
  let rising =
    Reading(
      ..creatures,
      history: ring([
        sample(
          at: 10_000,
          seq: 1,
          busy: None,
          log: counts(0, 2, 1),
          uptime: 10_000,
        ),
      ]),
    )
  assert monitor_status.supervisors_restarted(reading: rising)
    == ["Creatures restarted 2 times since the sampler began."]
  assert list.contains(
    monitor_status.judge(reading: rising).problems,
    "3 error or worse log lines in the last 10 s.",
  )
}

pub fn the_problems_list_the_down_rows_first_and_each_fact_once_test() -> Nil {
  use <- owned_test.run(5000)
  let reading =
    Reading(
      ..support.fresh(10_000),
      machine: Stale(MachineUp, host_reading.NoNewReading, 5000),
      server: Fresh(server_in(host_reading.ContainerExited), 10_000),
      connections: Stale(0, host_reading.ReadFailed("boom"), 8000),
      database: Stale(
        database_in(host_reading.ContainerExited, False),
        host_reading.NoNewReading,
        4000,
      ),
      updater: Fresh(
        Updater(
          held: False,
          lock: UpdateLockRun(77),
          last_line: support.last_line,
        ),
        10_000,
      ),
      live_lock: Fresh(
        LiveLockGone(kind: None, pid: Some(5), folder: None),
        10_000,
      ),
    )
  let verdict = monitor_status.judge(reading:)
  // The Down rows (D2, then D3) first, then the table's order: the connections
  // (L4), the one sentence for the two facts that had no new read (L5, the
  // longer of the two ages), the update (L10) and the live lock (L11).
  assert verdict
    == Verdict(word: Down, problems: [
      "The play server is exited.",
      "The play database is exited.",
      "The game connections could not be read: boom.",
      "The last read ended 6 s ago.",
      "An update is running (process 77).",
      "The live lock names a process that is gone.",
    ])
  assert list.unique(verdict.problems) == verdict.problems
    as "no sentence is listed twice"
}
