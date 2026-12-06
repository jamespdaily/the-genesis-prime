//// The Developer page's view of a reading, read as the HTML text a browser receives.
//// Expected values are the Developer page's rules: a card says its state in words
//// and in the role that state deserves (the palette's rule: green for
//// measurements, amber and red for state only), a fact last read some time ago
//// is shown dimmed with its age and why, and a reason that came from a script
//// is text, never markup. Which state has which role is a guess (a stopped
//// server is bad, a starting one warns); the words and roles are written out
//// in each row. The Bots card's roles are the Decided list of its issue's test
//// list: starting plain, running and finished ok, silent warn, stopped and no
//// soak run idle, failed and ended without a record bad.

import genesis_prime/platform/health/report as health_report
import genesis_prime/platform/health/tree
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import lustre/element
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/developer.{Model}
import tools/dashboard/host_reading.{
  type Reading, Database, Fresh, LiveLockClient, LiveLockGone, LiveLockOwnerless,
  LiveLockRun, MachineDown, Never, Reading, Server, Stale, UpdateLockFree,
  UpdateLockGone, UpdateLockOwnerless, UpdateLockRun, Updater,
}
import tools/dashboard/page.{DeveloperKey, Page}
import tools/dashboard/script
import tools/dashboard/soak_reading.{
  type Bots, type Outcome, Ended, Failed, NoSoak, Outcome, RanItsHours, Running,
  Silent, Soak, Starting, StoppedBySignal, WithoutRecord,
}
import tools/owned_test

fn html_of(reading: Reading) -> String {
  element.to_string(developer.view(Model(reading: Some(reading))))
}

/// The markup of the element that opens with `opening` and holds `>name<`: from its opening tag
/// to the next one's, or to the end of the document. `missing` says what the view lacks when none
/// does.
fn element_named(
  html: String,
  opening opening: String,
  name name: String,
  missing missing: String,
) -> String {
  let assert [_, ..pieces] = string.split(html, opening)
    as "the view holds no element of that kind"
  let assert Ok(found) =
    list.find(pieces, string.contains(_, ">" <> name <> "<"))
    as missing
  opening <> found
}

/// The markup of the fact named `name`.
fn fact(html: String, name: String) -> String {
  element_named(
    html,
    opening: "<div class=\"fact",
    name:,
    missing: "the view holds no fact named " <> name,
  )
}

fn fresh() -> Reading {
  support.fresh(1000)
}

/// The markup of the card titled `title`, from its opening tag to the next card's.
fn card_titled(reading: Reading, title: String) -> String {
  element_named(
    html_of(reading),
    opening: "<div class=\"card\">",
    name: title,
    missing: "the view holds no " <> title <> " card",
  )
}

/// The page's message type is a reading or the join, and nothing a card sends.
fn message_kind(message: developer.Message) -> String {
  case message {
    developer.Received(reading: _) -> "a reading"
    developer.Joining(join: _) -> "the join"
  }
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
        Server(
          state:,
          revision: Some("9d2015a0"),
          address: Some("192.168.1.5"),
          ready: False,
        ),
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
          ready: False,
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
  let supervised = fn(tree) {
    with_health(health_report.Report(..health, tree:))
  }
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
    Case(
      name: "a supervisor that answers shows its children and its restarts seen",
      reading: supervised(support.supervision()),
      fact: "Store",
      words: [">children 2, restarts seen 0<"],
      role: "role-data",
      absent: ["not answering"],
    ),
    Case(
      name: "a writers supervisor with one child",
      reading: supervised(support.supervision()),
      fact: "Writers",
      words: [">children 1, restarts seen 0<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "the creatures supervisor with 2400 children is counted, not listed",
      reading: supervised(support.supervision()),
      fact: "Creatures",
      words: [">children 2400, restarts seen 0<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "a units supervisor with three children",
      reading: supervised(support.supervision()),
      fact: "Units",
      words: [">children 3, restarts seen 0<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "a restart seen is the warning role, with the counts kept",
      reading: supervised(support.supervision_with_a_restart()),
      fact: "Creatures",
      words: [">children 2400, restarts seen 2<"],
      role: "role-warn",
      absent: [],
    ),
    Case(
      name: "a restart seen for one supervisor leaves the others in the data role",
      reading: supervised(support.supervision_with_a_restart()),
      fact: "Units",
      words: [">children 3, restarts seen 0<"],
      role: "role-data",
      absent: [],
    ),
    Case(
      name: "a supervisor that does not answer says so, on its own row, in the idle role",
      reading: supervised(support.supervision()),
      fact: "Maps",
      words: [">not answering<"],
      role: "role-idle",
      absent: ["children", "restarts seen"],
    ),
    Case(
      name: "a report with no tree shows one line, not listed, in the idle role",
      reading: supervised(None),
      fact: "Supervisors",
      words: [">not listed<"],
      role: "role-idle",
      absent: ["children", "restarts seen"],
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

  // The two shapes of the Supervision card differ: five rows with a tree, one line without.
  let supervisors = ["Store", "Writers", "Creatures", "Units", "Maps"]
  let with_tree = card_titled(supervised(support.supervision()), "Supervision")
  list.each(supervisors, fn(name) {
    assert string.contains(with_tree, ">" <> name <> "<")
      as { "a tree gives the row " <> name }
  })
  assert !string.contains(with_tree, ">Supervisors<")
    as "a tree gives no line saying it is not listed"
  assert list.length(string.split(with_tree, "<div class=\"fact")) == 6
    as "a tree gives five rows"
  let without_tree = card_titled(supervised(None), "Supervision")
  list.each(supervisors, fn(name) {
    assert !string.contains(without_tree, ">" <> name <> "<")
      as { "no tree gives no row " <> name }
  })
  assert list.length(string.split(without_tree, "<div class=\"fact")) == 2
    as "no tree gives one line"
}

/// The Developer page for the first read of a state script that printed the healthy lines
/// with `changes`: the text goes through `host_reading`, as the poller's read does.
fn first_read_html(changes: List(support.Change)) -> String {
  let outcome =
    host_reading.Ran(
      Ok(script.Finished(
        output: support.text(support.changed(changes)),
        status: 0,
      )),
    )
  let assert Some(reading) =
    host_reading.after_read(previous: None, outcome:, now_ms: 1000)
    as "a first read gives a reading"
  html_of(reading)
}

pub fn the_server_reads_as_starting_from_its_container_running_until_the_ready_line_is_read_test() -> Nil {
  use <- owned_test.run(5000)
  let reasons = "podman exited with status 125: Error: no such container"
  // Each row: the lines the state script printed for the server, the words the Server fact
  // must hold and must not hold, and its role (a role of "" is a fact with no reading).
  let rows = [
    #(
      "the container runs and the ready line is not read yet",
      [support.Set("server_ready", "no")],
      ["starting", "9d2015a0", "192.168.1.5"],
      ["running"],
      "role-warn",
    ),
    #(
      "the container runs and the ready line is read",
      [support.Set("server_ready", "yes")],
      ["running", "9d2015a0", "192.168.1.5"],
      ["starting"],
      "role-ok",
    ),
    #(
      "the log could not be read: neither word is guessed",
      [
        support.Set("server_ready", "unreadable"),
        support.Set("server_ready_reason", reasons),
      ],
      ["No reading: " <> reasons],
      ["starting", "running"],
      "",
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, changes, words, absent, role) = row
    let found = fact(first_read_html(changes), "Server")
    list.each(words, fn(word) {
      assert string.contains(found, word)
        as { name <> ": the Server fact lacks " <> word <> " in " <> found }
    })
    list.each(absent, fn(word) {
      assert !string.contains(found, word)
        as { name <> ": the Server fact holds " <> word <> " in " <> found }
    })
    case role {
      "" -> Nil
      _ -> {
        assert string.contains(found, role)
          as { name <> ": the role is not " <> role <> " in " <> found }
        Nil
      }
    }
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
  let check = fn(row: #(String, Reading, List(String), Bool), values) {
    let #(name, reading, words, has_value) = row
    let html = html_of(reading)
    list.each(values, fn(named: #(String, String)) {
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
  }
  list.each(rows, check(_, values))

  // The Bots card: each of its facts keeps the run it last showed, dimmed, with
  // the age and the reason of a read that failed, and says why when no read
  // gave a run.
  let bots = support.healthy_bots()
  let bots_values = [
    #("Soak run", "running"),
    #("Last result", "stopped"),
    #("Cooldown", "none"),
    #("Soak last line", support.soak_last_line),
  ]
  let bots_reading = fn(bots) {
    Reading(
      ..support.every_fact(
        composed_ms:,
        freshness: support.AllFresh(read_ms: composed_ms),
      ),
      bots:,
    )
  }
  let listing = "the soak folder could not be listed"
  list.each(
    [
      #(
        "the state script failed: the run is kept, dimmed, with its reason",
        bots_reading(Stale(
          bots,
          host_reading.ReadFailed("the state script exited with status 1"),
          read_ms,
        )),
        ["stale 17 s", "the state script exited with status 1"],
        True,
      ),
      #(
        "the soak could not be read: the run is kept, dimmed, with the script's reason",
        bots_reading(Stale(bots, host_reading.ReadFailed(listing), read_ms)),
        ["stale 17 s", listing],
        True,
      ),
      #(
        "no soak was ever read: each fact says why",
        bots_reading(Never(listing)),
        ["No reading: " <> listing],
        False,
      ),
    ],
    check(_, bots_values),
  )

  // The Supervision card reads the Health section, so a stale report dims its rows with the
  // Health card's age and reason, and a report never read says why on its one line.
  let supervised =
    health_report.Report(
      ..support.healthy_health(),
      tree: support.supervision(),
    )
  let supervision_values = [
    #("Store", "children 2, restarts seen 0"),
    #("Writers", "children 1, restarts seen 0"),
    #("Creatures", "children 2400, restarts seen 0"),
    #("Units", "children 3, restarts seen 0"),
    #("Maps", "not answering"),
  ]
  list.each(
    [
      #(
        "the report has not changed for 17 s: the tree is kept, dimmed, with the age and why",
        reading(Stale(
          support.shown_health(supervised),
          host_reading.Unchanged,
          read_ms,
        )),
        ["stale 17 s", "the report has not changed for 17 s"],
        True,
      ),
      #(
        "the state script failed: the tree is kept with its reason",
        reading(Stale(
          support.shown_health(supervised),
          host_reading.ReadFailed("the state script exited with status 1"),
          read_ms,
        )),
        ["stale 17 s", "the state script exited with status 1"],
        True,
      ),
    ],
    check(_, supervision_values),
  )
  check(
    #(
      "a stale report with no tree keeps its one line, dimmed",
      reading(Stale(health, host_reading.Unchanged, read_ms)),
      ["stale 17 s", "the report has not changed for 17 s"],
      True,
    ),
    [#("Supervisors", "not listed")],
  )
  check(
    #(
      "no report was ever read: the one line says why",
      reading(Never("no health.rec in " <> folder)),
      ["No reading: no health.rec in " <> folder],
      False,
    ),
    [#("Supervisors", "")],
  )

  // No reading at all: every card says so, the Health card, the Supervision card and the Bots
  // card beside the four others.
  let html = element.to_string(developer.view(Model(reading: None)))
  let assert [_, ..cards] = string.split(html, "<div class=\"card\">")
    as "the view holds no card"
  assert list.length(cards) == 7 as "seven cards"
  assert list.any(cards, string.contains(_, ">Health<")) as "a Health card"
  assert list.any(cards, string.contains(_, ">Supervision<"))
    as "a Supervision card"
  assert list.any(cards, string.contains(_, ">Bots<")) as "a Bots card"
  list.each(cards, fn(card) {
    assert string.contains(card, "No reading yet") as card
  })
}

/// A real run's outcome: finished after 28,804 s with a memory-growth alarm
/// (run 2026-12-04-165439).
fn finished_outcome() -> Outcome {
  Outcome(
    run: Some("2026-12-04-165439"),
    end: RanItsHours,
    length_s: Some(28_804),
    alarms: ["memory-growth"],
    early_ends: 2,
    first_mib: Some(1779),
    last_mib: Some(226),
  )
}

/// A run that failed in its preparation, as run 2026-12-04-075102 did: no
/// memory line.
fn prepare_failed_outcome() -> Outcome {
  Outcome(
    run: Some("2026-12-04-075102"),
    end: Failed("prepare failed for bot 1"),
    length_s: Some(0),
    alarms: [],
    early_ends: 0,
    first_mib: None,
    last_mib: None,
  )
}

fn bots_reading(bots: Bots) -> Reading {
  Reading(..fresh(), bots: Fresh(bots, 1000))
}

fn soak(
  standing standing: soak_reading.Standing,
  last last: option.Option(Outcome),
) -> Bots {
  Soak(
    standing:,
    last:,
    cooldown_left_s: None,
    last_line: support.soak_last_line,
  )
}

pub fn the_bots_card_says_each_run_state_in_words_and_in_the_role_it_deserves_test() -> Nil {
  use <- owned_test.run(5000)
  let run = support.soak_run
  let stopped = support.run_before()
  let ended = fn(outcome) { soak(standing: Ended(outcome), last: None) }
  let going = Running(run:, mib: 300, age_s: 65)
  let cases = [
    Case(
      name: "a run being started is plain text",
      reading: bots_reading(soak(standing: Starting, last: None)),
      fact: "Soak run",
      words: [">starting<"],
      role: "role-text",
      absent: ["running", "silent", "failed"],
    ),
    Case(
      name: "a run that writes its memory line is running, with its run, its memory and the age of the line",
      reading: bots_reading(soak(standing: going, last: Some(stopped))),
      fact: "Soak run",
      words: [">running<", "run " <> run, "300 MiB", "1 min"],
      role: "role-ok",
      absent: ["silent", "stopped"],
    ),
    Case(
      name: "a run whose last memory line is 151 s old is silent: a warning, with the age and the last memory",
      reading: bots_reading(soak(
        standing: Silent(run:, mib: 300, age_s: 151),
        last: Some(stopped),
      )),
      fact: "Soak run",
      words: [">silent<", "run " <> run, "300 MiB", "2 min"],
      role: "role-warn",
      absent: ["running"],
    ),
    Case(
      name: "a run that ran its hours is finished",
      reading: bots_reading(ended(finished_outcome())),
      fact: "Soak run",
      words: [">finished<", "run 2026-12-04-165439"],
      role: "role-ok",
      absent: ["failed", "stopped"],
    ),
    Case(
      name: "a run stopped for a live session is stopped, grey and not failed",
      reading: bots_reading(ended(stopped)),
      fact: "Soak run",
      words: [">stopped<", "run 2026-12-05-010011", "for a live session"],
      role: "role-idle",
      absent: ["failed", "role-bad"],
    ),
    Case(
      name: "a run stopped by a signal to the launcher is stopped too",
      reading: bots_reading(ended(Outcome(..stopped, end: StoppedBySignal))),
      fact: "Soak run",
      words: [">stopped<", "by a signal to the launcher"],
      role: "role-idle",
      absent: ["failed"],
    ),
    Case(
      name: "a run that failed in its preparation is failed, with the event",
      reading: bots_reading(ended(prepare_failed_outcome())),
      fact: "Soak run",
      words: [">failed<", "run 2026-12-04-075102", "prepare failed for bot 1"],
      role: "role-bad",
      absent: ["stopped", "finished"],
    ),
    Case(
      name: "a run that ended without writing an end is bad, with its run",
      reading: bots_reading(
        ended(Outcome(
          run: Some(run),
          end: WithoutRecord,
          length_s: None,
          alarms: [],
          early_ends: 0,
          first_mib: Some(1996),
          last_mib: Some(300),
        )),
      ),
      fact: "Soak run",
      words: [">ended without a record<", "run " <> run],
      role: "role-bad",
      absent: ["stopped", "finished"],
    ),
    Case(
      name: "a lock with no run folder at all ends without a record and names no run",
      reading: bots_reading(
        ended(Outcome(
          run: None,
          end: WithoutRecord,
          length_s: None,
          alarms: [],
          early_ends: 0,
          first_mib: None,
          last_mib: None,
        )),
      ),
      fact: "Soak run",
      words: [">ended without a record<", "no run folder"],
      role: "role-bad",
      absent: ["run 20"],
    ),
    Case(
      name: "a host with no soak folder says so, in grey",
      reading: bots_reading(NoSoak),
      fact: "Soak run",
      words: [">no soak run on this host<"],
      role: "role-idle",
      absent: ["failed", "running"],
    ),
    Case(
      name: "the last result of a run going: how the run before ended, its length, its alarms, its early bot ends and its memory",
      reading: bots_reading(soak(standing: going, last: Some(stopped))),
      fact: "Last result",
      words: [
        ">stopped<", "run 2026-12-05-010011", "for a live session", "ran 3 h",
        "alarms: none", "early bot ends: 0", "memory 1668 MiB at the start",
        "254 MiB at the end",
      ],
      role: "role-idle",
      absent: ["failed"],
    ),
    Case(
      name: "the last result names the alarm kinds and counts the early bot ends",
      reading: bots_reading(soak(
        standing: going,
        last: Some(finished_outcome()),
      )),
      fact: "Last result",
      words: [
        ">finished<", "ran 8 h", "alarms: memory-growth", "early bot ends: 2",
        "memory 1779 MiB at the start", "226 MiB at the end",
      ],
      role: "role-ok",
      absent: ["alarms: none"],
    ),
    Case(
      name: "a failed last result keeps its event and shows no memory it never wrote",
      reading: bots_reading(soak(
        standing: going,
        last: Some(prepare_failed_outcome()),
      )),
      fact: "Last result",
      words: [
        ">failed<",
        "prepare failed for bot 1",
        "ran 0 s",
        "no memory lines",
      ],
      role: "role-bad",
      absent: ["MiB"],
    ),
    Case(
      name: "an ended run is its own last result",
      reading: bots_reading(ended(finished_outcome())),
      fact: "Last result",
      words: [">finished<", "alarms: memory-growth"],
      role: "role-ok",
      absent: [],
    ),
    Case(
      name: "a run with no end has no length to show",
      reading: bots_reading(soak(
        standing: Starting,
        last: Some(Outcome(
          run: Some(run),
          end: WithoutRecord,
          length_s: None,
          alarms: [],
          early_ends: 0,
          first_mib: None,
          last_mib: None,
        )),
      )),
      fact: "Last result",
      words: [">ended without a record<", "no memory lines"],
      role: "role-bad",
      absent: ["ran "],
    ),
    Case(
      name: "the first run of a host has no earlier result",
      reading: bots_reading(soak(standing: Starting, last: None)),
      fact: "Last result",
      words: [">no earlier run<"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "a cooldown with 1,000 s left says how long, in grey",
      reading: bots_reading(Soak(
        standing: Ended(stopped),
        last: None,
        cooldown_left_s: Some(1000),
        last_line: support.soak_last_line,
      )),
      fact: "Cooldown",
      words: [">17 min left<"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "no cooldown says none",
      reading: bots_reading(soak(standing: Ended(stopped), last: None)),
      fact: "Cooldown",
      words: [">none<"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "the launcher's last line is shown as it is",
      reading: bots_reading(soak(standing: going, last: None)),
      fact: "Soak last line",
      words: [">" <> support.soak_last_line <> "<"],
      role: "role-text",
      absent: [],
    ),
    Case(
      name: "no last line says so",
      reading: bots_reading(Soak(
        standing: going,
        last: None,
        cooldown_left_s: None,
        last_line: "",
      )),
      fact: "Soak last line",
      words: [">no log line<"],
      role: "role-idle",
      absent: [],
    ),
    Case(
      name: "a last line that holds markup is text, never markup",
      reading: bots_reading(Soak(
        standing: going,
        last: None,
        cooldown_left_s: None,
        last_line: "<b>x</b>",
      )),
      fact: "Soak last line",
      words: ["&lt;b&gt;x&lt;/b&gt;"],
      role: "role-text",
      absent: ["<b>"],
    ),
    Case(
      name: "an event text that holds markup is text, never markup",
      reading: bots_reading(ended(
        Outcome(..prepare_failed_outcome(), end: Failed("<i>odd</i>")),
      )),
      fact: "Soak run",
      words: ["&lt;i&gt;odd&lt;/i&gt;"],
      role: "role-bad",
      absent: ["<i>"],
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

pub fn the_bots_card_holds_no_button_form_input_or_link_in_any_state_test() -> Nil {
  use <- owned_test.run(5000)
  let stopped = support.run_before()
  let going = Running(run: support.soak_run, mib: 300, age_s: 65)
  // Every state the card has, with its state word.
  let states = [
    #("starting", soak(standing: Starting, last: None)),
    #("running", soak(standing: going, last: Some(stopped))),
    #(
      "silent",
      soak(
        standing: Silent(run: support.soak_run, mib: 300, age_s: 151),
        last: Some(stopped),
      ),
    ),
    #("finished", soak(standing: Ended(finished_outcome()), last: None)),
    #("stopped", soak(standing: Ended(stopped), last: None)),
    #("failed", soak(standing: Ended(prepare_failed_outcome()), last: None)),
    #(
      "ended without a record",
      soak(
        standing: Ended(Outcome(
          run: None,
          end: WithoutRecord,
          length_s: None,
          alarms: [],
          early_ends: 0,
          first_mib: None,
          last_mib: None,
        )),
        last: None,
      ),
    ),
    #("no soak run on this host", NoSoak),
  ]
  let card_of = card_titled(_, "Bots")
  list.each(states, fn(state) {
    let card = card_of(bots_reading(state.1))
    assert string.contains(card, ">" <> state.0 <> "<")
      as { state.0 <> ": the card says its state" }
    list.each(support.controls, fn(control) {
      assert !string.contains(card, control)
        as { state.0 <> ": the card holds no " <> control }
    })
  })
  // The states a failed or missing read gives hold none either.
  list.each(
    [
      Reading(..fresh(), bots: Never("the soak folder could not be listed")),
      Reading(
        ..fresh(),
        bots: Stale(
          support.healthy_bots(),
          host_reading.ReadFailed("the soak folder could not be listed"),
          1000,
        ),
      ),
    ],
    fn(reading) {
      let card = card_of(reading)
      list.each(support.controls, fn(control) {
        assert !string.contains(card, control)
          as { "a card of a failed read holds no " <> control }
      })
    },
  )
  // The page's message type: a reading, or the join, and nothing the card sends.
  assert message_kind(developer.Received(reading: fresh())) == "a reading"
  assert message_kind(developer.Joining(join: fn() { Nil })) == "the join"
}

pub fn the_supervision_card_holds_no_button_form_input_or_link_in_any_state_test() -> Nil {
  use <- owned_test.run(5000)
  let answering =
    Some(
      dict.from_list(
        list.map(tree.all(), fn(key) {
          #(key, Some(tree.Counted(active: 4, restarts: 0)))
        }),
      ),
    )
  let supervised = fn(tree) {
    Reading(
      ..fresh(),
      health: Fresh(
        support.shown_health(
          health_report.Report(..support.healthy_health(), tree:),
        ),
        1000,
      ),
    )
  }
  // Every state the card has, with a word it says in that state.
  let states = [
    #("counts", ">children 4, restarts seen 0<", supervised(answering)),
    #(
      "a restart",
      ">children 2400, restarts seen 2<",
      supervised(support.supervision_with_a_restart()),
    ),
    #("a null entry", ">not answering<", supervised(support.supervision())),
    #("no tree", ">not listed<", supervised(None)),
  ]
  list.each(states, fn(state) {
    let card = card_titled(state.2, "Supervision")
    assert string.contains(card, state.1)
      as { state.0 <> ": the card says " <> state.1 }
    list.each(support.controls, fn(control) {
      assert !string.contains(card, control)
        as { state.0 <> ": the card holds no " <> control }
    })
  })
  // The states a failed or missing read gives hold none either.
  list.each(
    [
      Reading(..fresh(), health: Never("no health.rec in the sitting folder")),
      Reading(
        ..fresh(),
        health: Stale(
          support.shown_health(
            health_report.Report(
              ..support.healthy_health(),
              tree: support.supervision(),
            ),
          ),
          host_reading.ReadFailed("the state script exited with status 1"),
          1000,
        ),
      ),
    ],
    fn(reading) {
      let card = card_titled(reading, "Supervision")
      list.each(support.controls, fn(control) {
        assert !string.contains(card, control)
          as { "a card of a failed read holds no " <> control }
      })
    },
  )
  // The page's message type is unchanged: a reading, or the join.
  assert message_kind(developer.Received(reading: fresh())) == "a reading"
  assert message_kind(developer.Joining(join: fn() { Nil })) == "the join"
}

pub fn the_developer_page_lists_the_seven_cards_in_order_test() -> Nil {
  use <- owned_test.run(5000)
  let html = html_of(fresh())
  // Each card opens with its title; the titles in the order the page draws them.
  let titles = case
    string.split(html, "<div class=\"card\"><div class=\"label\">")
  {
    [_before, ..cards] ->
      list.map(cards, fn(card) {
        case string.split(card, "<") {
          [title, ..] -> title
          [] -> ""
        }
      })
    [] -> []
  }
  assert titles
    == [
      "Play service",
      "Play database",
      "Updater",
      "Live lock",
      "Health",
      "Supervision",
      "Bots",
    ]
  assert string.contains(html, "<h2>Developer</h2>")
    as "the page's heading is Developer"
  assert !string.contains(html, "<h2>Overview</h2>")
    as "the page is not headed Overview"
  assert developer.page() == Page(DeveloperKey, "Developer", "/developer")
    as "the page's tab is Developer at /developer"
}
