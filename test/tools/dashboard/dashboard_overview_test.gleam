//// The Overview's view of a reading, read as the HTML text a browser receives.
//// Expected values are the Overview's rules: a card says its state in words
//// and in the role that state deserves (the palette's rule: green for
//// measurements, amber and red for state only), a fact last read some time ago
//// is shown dimmed with its age and why, and a reason that came from a script
//// is text, never markup. Which state has which role is a guess (a stopped
//// server is bad, a starting one warns); the words and roles are written out
//// in each row.

import genesis_prime/platform/health/report as health_report
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import lustre/element
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/host_reading.{
  type Reading, Database, Fresh, LiveLockClient, LiveLockGone, LiveLockOwnerless,
  LiveLockRun, MachineDown, Never, Reading, Server, Stale, UpdateLockFree,
  UpdateLockGone, UpdateLockOwnerless, UpdateLockRun, Updater,
}
import tools/dashboard/overview.{Model}
import tools/owned_test

fn html_of(reading: Reading) -> String {
  element.to_string(overview.view(Model(reading: Some(reading))))
}

/// The markup of the fact named `name`: from its opening tag to the next
/// fact's, or to the end of the document.
fn fact(html: String, name: String) -> String {
  let assert [_, ..facts] = string.split(html, "<div class=\"fact")
    as "the view holds no fact"
  let assert Ok(found) =
    list.find(facts, string.contains(_, ">" <> name <> "<"))
    as { "the view holds no fact named " <> name }
  "<div class=\"fact" <> found
}

fn fresh() -> Reading {
  support.fresh(1000)
}

type Case {
  Case(
    name: String,
    reading: Reading,
    fact: String,
    words: List(String),
    role: String,
    absent: List(String),
  )
}

pub fn a_card_shows_its_state_in_words_and_in_the_role_that_state_deserves_test() -> Nil {
  use <- owned_test.run(5000)
  let at = 1000
  let server = fn(state) {
    Reading(
      ..fresh(),
      server: Fresh(
        Server(state:, revision: Some("9d2015a0"), address: Some("192.168.1.5")),
        at,
      ),
    )
  }
  let missing_server =
    Reading(
      ..fresh(),
      server: Fresh(
        Server(
          state: host_reading.ContainerMissing,
          revision: None,
          address: None,
        ),
        at,
      ),
    )
  let database = fn(state, ready) {
    Reading(..fresh(), database: Fresh(Database(state:, ready:), at))
  }
  let updater = fn(held, lock) {
    Reading(
      ..fresh(),
      updater: Fresh(Updater(held:, lock:, last_line: support.last_line), at),
    )
  }
  let live = fn(lock) { Reading(..fresh(), live_lock: Fresh(lock, at)) }
  let health = support.healthy_health()
  let with_health = fn(report) {
    Reading(..fresh(), health: Fresh(support.shown_health(report), at))
  }
  let busy = fn(share) {
    with_health(health_report.Report(..health, busy_share: share))
  }
  let uptime = fn(uptime_ms) {
    with_health(health_report.Report(..health, uptime_ms:))
  }
  let counts = fn(log) { with_health(health_report.Report(..health, log:)) }
  let cases = [
    Case(
      name: "the server runs: its revision and address are shown",
      reading: fresh(),
      fact: "Server",
      words: ["running", "9d2015a0", "192.168.1.5"],
      role: "role-ok",
      absent: [],
    ),
    Case(
      name: "the server is stopping",
      reading: server(host_reading.ContainerStopping),
      fact: "Server",
      words: ["stopping"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "the server is created",
      reading: server(host_reading.ContainerCreated),
      fact: "Server",
      words: ["created"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "the server has exited",
      reading: server(host_reading.ContainerExited),
      fact: "Server",
      words: ["exited"],
      role: "role-bad",
      absent: [],
    ),
    Case(
      name: "the server is missing",
      reading: missing_server,
      fact: "Server",
      words: ["missing"],
      role: "role-bad",
      absent: [],
    ),
    Case(
      name: "the machine is up",
      reading: fresh(),
      fact: "Machine",
      words: ["up"],
      role: "role-ok",
      absent: [],
    ),
    Case(
      name: "the machine is down",
      reading: Reading(..fresh(), machine: Fresh(MachineDown, at)),
      fact: "Machine",
      words: ["down"],
      role: "role-bad",
      absent: [],
    ),
    Case(
      name: "three game connections are a number in the measurement role",
      reading: Reading(..fresh(), connections: Fresh(3, at)),
      fact: "Connections",
      words: ["3"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "the database is ready",
      reading: fresh(),
      fact: "Database",
      words: ["running", "ready"],
      role: "role-ok",
      absent: ["not ready"],
    ),
    Case(
      name: "the database runs and is not ready",
      reading: database(host_reading.ContainerRunning, False),
      fact: "Database",
      words: ["running, not ready"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "the database has exited",
      reading: database(host_reading.ContainerExited, False),
      fact: "Database",
      words: ["exited"],
      role: "role-bad",
      absent: [],
    ),
    Case(
      name: "the database is missing",
      reading: database(host_reading.ContainerMissing, False),
      fact: "Database",
      words: ["missing"],
      role: "role-bad",
      absent: [],
    ),
    Case(
      name: "the service is held",
      reading: updater(True, UpdateLockFree),
      fact: "Hold",
      words: [
        "held",
      ],
      role: "role-warn",
      absent: ["not held"],
    ),
    Case(
      name: "the service is not held",
      reading: fresh(),
      fact: "Hold",
      words: ["not held"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "the update lock is free",
      reading: fresh(),
      fact: "Update lock",
      words: ["free"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "the update lock's owner runs",
      reading: updater(False, UpdateLockRun(40_826)),
      fact: "Update lock",
      words: ["running", "40826"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "the update lock has no owner yet",
      reading: updater(False, UpdateLockOwnerless),
      fact: "Update lock",
      words: ["being taken"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "the update lock's owner is gone",
      reading: updater(False, UpdateLockGone(Some(4242))),
      fact: "Update lock",
      words: ["owner gone", "4242"],
      role: "role-bad",
      absent: [],
    ),
    Case(
      name: "the updater's last line is shown as it is",
      reading: fresh(),
      fact: "Last line",
      words: [support.last_line],
      role: "role-text",
      absent: [],
    ),
    Case(
      name: "the live lock is free",
      reading: fresh(),
      fact: "Lock",
      words: ["free"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "a client start holds the live lock",
      reading: live(LiveLockClient(pid: 777, folder: None)),
      fact: "Lock",
      words: ["client", "777"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "a run holds the live lock from a folder",
      reading: live(LiveLockRun(
        pid: 888,
        folder: Some("/Users/jimd/sittings/a b"),
      )),
      fact: "Lock",
      words: ["run", "888", "/Users/jimd/sittings/a b"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "the live lock has no owner yet",
      reading: live(LiveLockOwnerless(kind: None, folder: None)),
      fact: "Lock",
      words: ["being written"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "the live lock's owner is gone",
      reading: live(LiveLockGone(
        kind: Some("run"),
        pid: Some(999),
        folder: Some("/sittings/x"),
      )),
      fact: "Lock",
      words: ["owner gone", "999", "run", "/sittings/x"],
      role: "role-bad",
      absent: [],
    ),
    Case(
      name: "a busy share of 0.123 is 12.3 percent, a measurement",
      reading: busy(Some(0.123)),
      fact: "Busy share",
      words: [">12.3 %<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "a busy share of 0.0 is 0.0 percent",
      reading: busy(Some(0.0)),
      fact: "Busy share",
      words: [">0.0 %<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "a busy share of 1.0 is 100.0 percent",
      reading: busy(Some(1.0)),
      fact: "Busy share",
      words: [">100.0 %<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "123456789 bytes of memory are 117.7 MiB",
      reading: fresh(),
      fact: "Memory",
      words: [">117.7 MiB<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "1234 processes are a count",
      reading: fresh(),
      fact: "Processes",
      words: [">1234<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "3 warnings are a count",
      reading: fresh(),
      fact: "Warnings",
      words: [">3<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "1 error is a count",
      reading: fresh(),
      fact: "Errors",
      words: [">1<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "no critical lines is a count of 0",
      reading: fresh(),
      fact: "Critical or worse",
      words: [">0<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "5000 ms of uptime is 5 s",
      reading: uptime(5000),
      fact: "Uptime",
      words: [">5 s<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "180000 ms of uptime is 3 min",
      reading: uptime(180_000),
      fact: "Uptime",
      words: [">3 min<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "500000000 ms of uptime is 138 h",
      reading: uptime(500_000_000),
      fact: "Uptime",
      words: [">138 h<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "a first report has no busy share yet",
      reading: busy(None),
      fact: "Busy share",
      words: [">no sample yet<"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "a report with no log counts says so for warnings",
      reading: counts(None),
      fact: "Warnings",
      words: [">not counted<"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "a report with no log counts says so for errors",
      reading: counts(None),
      fact: "Errors",
      words: [">not counted<"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "a report with no log counts says so for critical or worse",
      reading: counts(None),
      fact: "Critical or worse",
      words: [">not counted<"],
      role: "role-idle",
      absent: [],
    ),
  ]
  list.each(cases, fn(row) {
    let found = fact(html_of(row.reading), row.fact)
    list.each(row.words, fn(word) {
      assert string.contains(found, word) as { row.name <> ": " <> word }
    })
    list.each(row.absent, fn(word) {
      assert !string.contains(found, word) as { row.name <> ": not " <> word }
    })
    assert string.contains(found, row.role) as { row.name <> ": " <> row.role }
    list.each(
      [
        "role-ok",
        "role-warn",
        "role-bad",
        "role-idle",
        "role-data",
        "role-text",
      ]
        |> list.filter(fn(role) { role != row.role }),
      fn(other) {
        assert !string.contains(found, other)
          as { row.name <> ": only " <> row.role }
      },
    )
    assert !string.contains(found, "stale") as { row.name <> ": a fresh fact" }
  })
}

pub fn a_stale_or_unread_health_report_says_its_age_and_why_and_no_reading_yet_says_so_test() -> Nil {
  use <- owned_test.run(5000)
  let health = support.shown_health(support.healthy_health())
  // Each fact of the card with the value the healthy report gives it.
  let values = [
    #("Busy share", "12.3 %"),
    #("Memory", "117.7 MiB"),
    #("Processes", "1234"),
    #("Warnings", "3"),
    #("Errors", "1"),
    #("Critical or worse", "0"),
    #("Uptime", "1 min"),
  ]
  let read_ms = 1000
  let composed_ms = 18_000
  let reading = fn(health) {
    Reading(
      ..support.every_fact(
        composed_ms:,
        freshness: support.AllFresh(read_ms: composed_ms),
      ),
      health:,
    )
  }
  let folder = "2026-12-05-102458-play-b0ad5aa"
  let rows = [
    #(
      "the report has not changed for 17 s: the values are kept, dimmed, with the age and why",
      reading(Stale(health, host_reading.Unchanged, read_ms)),
      ["stale 17 s", "the report has not changed for 17 s"],
      True,
    ),
    #(
      "the state script failed: the same values with its reason",
      reading(Stale(
        health,
        host_reading.ReadFailed("the state script exited with status 1"),
        read_ms,
      )),
      ["stale 17 s", "the state script exited with status 1"],
      True,
    ),
    #(
      "no report was ever read: each fact says why",
      reading(Never("no health.rec in " <> folder)),
      ["No reading: no health.rec in " <> folder],
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, reading, words, has_value) = row
    let html = html_of(reading)
    list.each(values, fn(named) {
      let found = fact(html, named.0)
      list.each(words, fn(word) {
        assert string.contains(found, word)
          as { name <> ": " <> named.0 <> ": " <> word }
      })
      case has_value {
        True -> {
          assert string.contains(found, ">" <> named.1 <> "<")
            as { name <> ": " <> named.0 <> " keeps " <> named.1 }
          assert string.contains(found, "fact stale")
            as { name <> ": " <> named.0 <> " is dimmed" }
        }
        False -> {
          assert !string.contains(found, "role-")
            as { name <> ": " <> named.0 <> " shows no value" }
          assert !string.contains(found, "stale")
            as { name <> ": " <> named.0 <> " is not dimmed" }
        }
      }
    })
  })

  // No reading at all: the Health card says so, beside the four others.
  let html = element.to_string(overview.view(Model(reading: None)))
  let assert [_, ..cards] = string.split(html, "<div class=\"card\">")
    as "the view holds no card"
  assert list.length(cards) == 5 as "five cards"
  assert list.any(cards, string.contains(_, ">Health<")) as "a Health card"
  list.each(cards, fn(card) {
    assert string.contains(card, "No reading yet") as card
  })
}
