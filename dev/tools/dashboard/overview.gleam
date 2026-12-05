//// The Overview page: a card for the play service, the play database, the
//// updater, the live lock, the server's health and the soak run (Bots), each
//// saying its state in words and in the role that state deserves, as of the
//// latest reading the poller sent.
////
//// ```text
//// poller (host) ──Reading──► runtime (one per tab) ──view──► tab
////                  joined from the runtime's own process, so its answer queues behind the selector merge (`subscription`)
//// ```
////
//// - A tab's runtime subscribes to the poller when it starts, and the poller
////   drops it when the runtime ends.
//// - A card says "No reading yet" until the first reading arrives.
//// - A fact last read some time ago is shown with its last value, dimmed,
////   with its age and why it is stale; a fact never read says why.
//// - A reason or a line that came from a script is text, never markup.
//// - The Health card is measurements only, so every value is in the measurement
////   role; a measurement the report has no value for (the first report's busy
////   share, a report with no log counts) is idle. Units and the largest whole
////   unit of a duration are a guess.
//// - The Bots card is read-only: it holds no button, form, input or link. Its
////   states are starting (plain text), running (ok), silent (warn: the run holds
////   the lock and its memory line is old), finished (ok), stopped (idle: the
////   launcher stopped the run for a live session or a signal, which is not a
////   failure), failed and ended without a record (bad), and no soak run on this
////   host (idle). The last result is the run that ended, with its length, alarm
////   kinds, early bot ends and memory. A cooldown is shown rounded up to the
////   minute.
//// - A state's role is the palette's: green for measurements, amber and red
////   for state only. Which state has which role is a guess: a state that needs
////   a person to act (a stopped server, a lock whose owner is gone) is bad, a
////   state that passes by itself (starting, a lock being taken) warns, and a
////   state with nothing to do is idle.

import genesis_prime/platform/health/report as health_report
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import lustre
import lustre/attribute
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import tools/dashboard/host
import tools/dashboard/host_reading.{
  type ContainerState, type LiveLock, type Reading, type Section,
}
import tools/dashboard/page.{type Page, OverviewKey, Page}
import tools/dashboard/read_poll
import tools/dashboard/soak_reading.{
  type Bots, type End, type Outcome, type Standing,
}
import tools/dashboard/subscription

/// What the Overview holds: the latest reading, once there is one.
pub type Model {
  Model(reading: Option(Reading))
}

/// What the Overview is told: the poller sent a reading, or the page is to join
/// the poller from its runtime's own process (`join`, see `subscription`).
pub type Message {
  Received(reading: Reading)
  Joining(join: fn() -> Nil)
}

/// How a state looks: the palette role its words are shown in.
type Role {
  RoleOk
  RoleWarn
  RoleBad
  RoleIdle
  RoleData
  RolePlain
}

/// A fact's value as the page shows it: its words, their role, and a detail.
type Shown {
  Shown(words: String, role: Role, detail: Option(String))
}

/// The Overview as an entry of the page list.
pub fn page() -> Page {
  Page(key: OverviewKey, title: "Overview", path: "/")
}

/// The Overview as a server component: its start argument is the poller it
/// subscribes to.
pub fn app() -> lustre.App(Subject(host.Message), Model, Message) {
  lustre.application(init, update, view)
}

fn init(poller: Subject(host.Message)) -> #(Model, Effect(Message)) {
  #(
    Model(reading: None),
    subscription.open(
      join: fn(subject) {
        read_poll.subscribe(poll: poller, subscriber: subject)
      },
      received: Received,
      joining: Joining,
    ),
  )
}

fn update(model: Model, message: Message) -> #(Model, Effect(Message)) {
  case message {
    Received(reading:) -> #(Model(reading: Some(reading)), effect.none())
    Joining(join:) -> #(model, subscription.joined(join))
  }
}

/// The Overview's content.
pub fn view(model: Model) -> Element(Message) {
  let cards = [
    #("Play service", play_service),
    #("Play database", play_database),
    #("Updater", updater),
    #("Live lock", live_lock),
    #("Health", health),
    #("Bots", bots),
  ]
  html.section([], [
    html.h2([], [html.text("Overview")]),
    html.div(
      [attribute.class("grid")],
      list.map(cards, fn(entry) {
        card(entry.0, option.map(model.reading, entry.1))
      }),
    ),
  ])
}

fn card(
  title: String,
  facts: Option(List(Element(Message))),
) -> Element(Message) {
  html.div([attribute.class("card")], [
    html.div([attribute.class("label")], [html.text(title)]),
    ..case facts {
      None -> [
        html.p([attribute.class("empty")], [html.text("No reading yet")]),
      ]
      Some(facts) -> facts
    }
  ])
}

fn play_service(reading: Reading) -> List(Element(Message)) {
  [
    fact(reading, "Machine", reading.machine, fn(machine) {
      case machine {
        host_reading.MachineUp -> Shown("up", RoleOk, None)
        host_reading.MachineDown -> Shown("down", RoleBad, None)
      }
    }),
    fact(reading, "Server", reading.server, fn(server) {
      let labels =
        list.filter_map(
          [
            option.map(server.revision, fn(revision) { "revision " <> revision }),
            option.map(server.address, fn(address) { "address " <> address }),
          ],
          option.to_result(_, Nil),
        )
      let shown = container(server.state)
      Shown(..shown, detail: case labels {
        [] -> None
        labels -> Some(string.join(labels, ", "))
      })
    }),
    fact(reading, "Connections", reading.connections, fn(count) {
      Shown(int.to_string(count), RoleData, None)
    }),
  ]
}

fn play_database(reading: Reading) -> List(Element(Message)) {
  [
    fact(reading, "Database", reading.database, fn(database) {
      case database.state, database.ready {
        host_reading.ContainerRunning, True ->
          Shown("running, ready", RoleOk, None)
        host_reading.ContainerRunning, False ->
          Shown("running, not ready", RoleWarn, None)
        state, _ -> container(state)
      }
    }),
  ]
}

fn updater(reading: Reading) -> List(Element(Message)) {
  [
    fact(reading, "Hold", reading.updater, fn(updater) {
      case updater.held {
        True -> Shown("held", RoleWarn, None)
        False -> Shown("not held", RoleIdle, None)
      }
    }),
    fact(reading, "Update lock", reading.updater, fn(updater) {
      case updater.lock {
        host_reading.UpdateLockFree -> Shown("free", RoleIdle, None)
        host_reading.UpdateLockRun(pid:) ->
          Shown(
            "running (process " <> int.to_string(pid) <> ")",
            RoleWarn,
            None,
          )
        host_reading.UpdateLockOwnerless -> Shown("being taken", RoleWarn, None)
        host_reading.UpdateLockGone(pid:) ->
          Shown("owner gone" <> process_words(pid), RoleBad, None)
      }
    }),
    fact(reading, "Last line", reading.updater, fn(updater) {
      case updater.last_line {
        "" -> Shown("no log line", RoleIdle, None)
        line -> Shown(line, RolePlain, None)
      }
    }),
  ]
}

fn live_lock(reading: Reading) -> List(Element(Message)) {
  [
    fact(reading, "Lock", reading.live_lock, fn(lock: LiveLock) {
      case lock {
        host_reading.LiveLockFree -> Shown("free", RoleIdle, None)
        host_reading.LiveLockClient(pid:, folder:) ->
          Shown(
            "held by a client start (process " <> int.to_string(pid) <> ")",
            RoleWarn,
            folder,
          )
        host_reading.LiveLockRun(pid:, folder:) ->
          Shown(
            "held by a run (process " <> int.to_string(pid) <> ")",
            RoleWarn,
            folder,
          )
        host_reading.LiveLockOwnerless(kind:, folder:) ->
          Shown("being written", RoleWarn, owner_detail(kind, folder))
        host_reading.LiveLockGone(kind:, pid:, folder:) ->
          Shown(
            "owner gone" <> process_words(pid),
            RoleBad,
            owner_detail(kind, folder),
          )
      }
    }),
  ]
}

fn health(reading: Reading) -> List(Element(Message)) {
  let report_fact = fn(name, show: fn(health_report.Report) -> Shown) {
    fact(reading, name, reading.health, fn(health: host_reading.Health) {
      show(health.report)
    })
  }
  let count = fn(count) { Shown(int.to_string(count), RoleData, None) }
  let log_count = fn(report: health_report.Report, of) {
    case report.log {
      Some(counts) -> count(of(counts))
      None -> Shown("not counted", RoleIdle, None)
    }
  }
  [
    report_fact("Busy share", fn(report) {
      case report.busy_share {
        Some(share) ->
          Shown(tenths(float.round(share *. 1000.0)) <> " %", RoleData, None)
        None -> Shown("no sample yet", RoleIdle, None)
      }
    }),
    report_fact("Memory", fn(report) {
      Shown(
        tenths({ report.memory_bytes * 10 + bytes_per_mib / 2 } / bytes_per_mib)
          <> " MiB",
        RoleData,
        None,
      )
    }),
    report_fact("Processes", fn(report) { count(report.processes) }),
    report_fact("Warnings", fn(report) {
      log_count(report, fn(counts) { counts.warning })
    }),
    report_fact("Errors", fn(report) {
      log_count(report, fn(counts) { counts.error })
    }),
    report_fact("Critical or worse", fn(report) {
      log_count(report, fn(counts) { counts.critical_or_worse })
    }),
    report_fact("Uptime", fn(report) {
      Shown(duration_words(report.uptime_ms), RoleData, None)
    }),
  ]
}

fn bots(reading: Reading) -> List(Element(Message)) {
  [
    fact(reading, "Soak run", reading.bots, fn(bots: Bots) {
      case bots {
        soak_reading.NoSoak -> Shown("no soak run on this host", RoleIdle, None)
        soak_reading.Soak(standing:, ..) -> standing_shown(standing)
      }
    }),
    fact(reading, "Last result", reading.bots, fn(bots: Bots) {
      case bots {
        soak_reading.Soak(standing: soak_reading.Ended(outcome:), ..)
        | soak_reading.Soak(last: Some(outcome), ..) -> result_shown(outcome)
        soak_reading.NoSoak | soak_reading.Soak(..) ->
          Shown("no earlier run", RoleIdle, None)
      }
    }),
    fact(reading, "Cooldown", reading.bots, fn(bots: Bots) {
      case bots {
        soak_reading.Soak(cooldown_left_s: Some(seconds), ..) ->
          Shown(left_words(seconds), RoleIdle, None)
        soak_reading.NoSoak | soak_reading.Soak(..) ->
          Shown("none", RoleIdle, None)
      }
    }),
    fact(reading, "Soak last line", reading.bots, fn(bots: Bots) {
      case bots {
        soak_reading.Soak(last_line:, ..) if last_line != "" ->
          Shown(last_line, RolePlain, None)
        soak_reading.NoSoak | soak_reading.Soak(..) ->
          Shown("no log line", RoleIdle, None)
      }
    }),
  ]
}

/// How the soak run stands: its state in words, and for a run going or ended its
/// run, its memory and the age of its last memory line, or how it ended.
fn standing_shown(standing: Standing) -> Shown {
  case standing {
    soak_reading.Starting -> Shown("starting", RolePlain, None)
    soak_reading.Running(run:, mib:, age_s:) ->
      Shown("running", RoleOk, Some(going_words(run:, mib:, age_s:)))
    soak_reading.Silent(run:, mib:, age_s:) ->
      Shown("silent", RoleWarn, Some(going_words(run:, mib:, age_s:)))
    soak_reading.Ended(outcome:) -> {
      let #(words, role, reason) = end_words(outcome.end)
      Shown(
        words,
        role,
        Some(string.join([run_words(outcome), ..reason], ", ")),
      )
    }
  }
}

fn going_words(run run: String, mib mib: Int, age_s age_s: Int) -> String {
  "run "
  <> run
  <> ", "
  <> int.to_string(mib)
  <> " MiB, last memory line "
  <> duration_words(age_s * 1000)
  <> " ago"
}

/// What an ended run came to: its end in words, then its run, its reason, its length,
/// its alarm kinds, its early bot ends and its memory at the start and the end.
fn result_shown(outcome: Outcome) -> Shown {
  let #(words, role, reason) = end_words(outcome.end)
  let length = case outcome.length_s {
    Some(seconds) -> ["ran " <> duration_words(seconds * 1000)]
    None -> []
  }
  let alarms = case outcome.alarms {
    [] -> "alarms: none"
    kinds -> "alarms: " <> string.join(kinds, ", ")
  }
  let memory = case outcome.first_mib, outcome.last_mib {
    Some(first), Some(last) -> [
      "memory "
      <> int.to_string(first)
      <> " MiB at the start, "
      <> int.to_string(last)
      <> " MiB at the end",
    ]
    Some(first), None -> [
      "memory " <> int.to_string(first) <> " MiB at the start",
    ]
    None, Some(last) -> ["memory " <> int.to_string(last) <> " MiB at the end"]
    None, None -> ["no memory lines"]
  }
  Shown(
    words,
    role,
    Some(string.join(
      list.flatten([
        [run_words(outcome)],
        reason,
        length,
        [alarms, "early bot ends: " <> int.to_string(outcome.early_ends)],
        memory,
      ]),
      ", ",
    )),
  )
}

/// The run an outcome belongs to, in words.
fn run_words(outcome: Outcome) -> String {
  case outcome.run {
    Some(run) -> "run " <> run
    None -> "no run folder"
  }
}

/// How a run ended: the state word, its role and the reason, when there is one. A
/// stop the launcher made for a live session or a signal is a stop, not a failure.
fn end_words(end: End) -> #(String, Role, List(String)) {
  case end {
    soak_reading.RanItsHours -> #("finished", RoleOk, [])
    soak_reading.StoppedForLiveSession -> #("stopped", RoleIdle, [
      "for a live session",
    ])
    soak_reading.StoppedBySignal -> #("stopped", RoleIdle, [
      "by a signal to the launcher",
    ])
    soak_reading.Failed(event:) -> #("failed", RoleBad, [event])
    soak_reading.WithoutRecord -> #("ended without a record", RoleBad, [])
  }
}

/// "17 min left": a time left, in seconds, rounded up to the minute so a cooldown
/// that lasts is never shown as passed.
fn left_words(seconds: Int) -> String {
  let rounded = case seconds < 60 {
    True -> seconds
    False -> { seconds + 59 } / 60 * 60
  }
  duration_words(rounded * 1000) <> " left"
}

const bytes_per_mib = 1_048_576

/// A count of tenths as a decimal: 123 is "12.3".
fn tenths(tenths: Int) -> String {
  int.to_string(tenths / 10) <> "." <> int.to_string(tenths % 10)
}

fn process_words(pid: Option(Int)) -> String {
  case pid {
    Some(pid) -> " (process " <> int.to_string(pid) <> ")"
    None -> ""
  }
}

fn owner_detail(
  kind: Option(String),
  folder: Option(String),
) -> Option(String) {
  let parts =
    list.filter_map(
      [
        option.map(kind, fn(kind) { "kind " <> kind }),
        option.map(folder, fn(folder) { "folder " <> folder }),
      ],
      option.to_result(_, Nil),
    )
  case parts {
    [] -> None
    parts -> Some(string.join(parts, ", "))
  }
}

fn container(state: ContainerState) -> Shown {
  case state {
    host_reading.ContainerRunning -> Shown("running", RoleOk, None)
    host_reading.ContainerStopping -> Shown("stopping", RoleWarn, None)
    host_reading.ContainerCreated -> Shown("created", RoleWarn, None)
    host_reading.ContainerExited -> Shown("exited", RoleBad, None)
    host_reading.ContainerMissing -> Shown("missing", RoleBad, None)
  }
}

/// One fact of a card, from its section of the reading: its value in words,
/// with its age and reason when it is stale, or why it was never read.
fn fact(
  reading: Reading,
  name: String,
  section: Section(a),
  show: fn(a) -> Shown,
) -> Element(Message) {
  case section {
    host_reading.Never(reason:) ->
      html.div([attribute.class("fact")], [
        html.span([attribute.class("name")], [html.text(name)]),
        html.span([attribute.class("empty")], [
          html.text("No reading: " <> reason),
        ]),
      ])
    host_reading.Fresh(value:, ..) ->
      shown(name:, shown: show(value), stale: None)
    host_reading.Stale(value:, cause:, read_ms:) -> {
      let age = reading.composed_ms - read_ms
      shown(name:, shown: show(value), stale: Some(stale_words(cause, age)))
    }
  }
}

fn shown(
  name name: String,
  shown shown: Shown,
  stale stale: Option(String),
) -> Element(Message) {
  html.div(
    [
      attribute.classes([
        #("fact", True),
        #("stale", option.is_some(stale)),
        #(role_class(shown.role), True),
      ]),
    ],
    list.flatten([
      [
        html.span([attribute.class("name")], [html.text(name)]),
        html.span([attribute.class("state")], [html.text(shown.words)]),
      ],
      case shown.detail {
        Some(detail) -> [
          html.span([attribute.class("detail")], [html.text(detail)]),
        ]
        None -> []
      },
      case stale {
        Some(words) -> [html.span([attribute.class("why")], [html.text(words)])]
        None -> []
      },
    ]),
  )
}

fn role_class(role: Role) -> String {
  case role {
    RoleOk -> "role-ok"
    RoleWarn -> "role-warn"
    RoleBad -> "role-bad"
    RoleIdle -> "role-idle"
    RoleData -> "role-data"
    RolePlain -> "role-text"
  }
}

/// "stale 12 s: the reason".
fn stale_words(cause: host_reading.Cause, age_ms: Int) -> String {
  let reason = case cause {
    host_reading.ReadFailed(reason:) -> reason
    host_reading.NoNewReading ->
      "no new reading for " <> int.to_string(int.max(0, age_ms) / 1000) <> " s"
    host_reading.Unchanged ->
      "the report has not changed for " <> duration_words(age_ms)
  }
  "stale " <> duration_words(age_ms) <> ": " <> reason
}

/// A length of time in the largest whole unit: "5 s", "3 min", "138 h".
fn duration_words(ms: Int) -> String {
  case int.max(0, ms) / 1000 {
    seconds if seconds < 60 -> int.to_string(seconds) <> " s"
    seconds if seconds < 3600 -> int.to_string(seconds / 60) <> " min"
    seconds -> int.to_string(seconds / 3600) <> " h"
  }
}
