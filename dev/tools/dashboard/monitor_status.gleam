//// The monitor page's status word and the problems in plain words, one pure
//// judgement of a reading as of its own `composed_ms`.
////
//// ```text
//// Reading ──judge──► Verdict(word, problems)
////                      │ Down rows first, then Needs a look rows in the order below,
////                      │ the word the worst class that has a row
//// ```
////
//// Down: the Podman machine does not answer (which hides the next two, whose
//// facts are then unknown); the play server is not running; the play database is
//// not running. Needs a look: the database runs but is not ready; no health
//// report, or one that has stopped changing, while the server runs; a fact that
//// could not be read; a read that ended long ago; a supervisor that restarted; a
//// rise in the error or the warning log lines; busy schedulers; an update that
//// runs or whose lock names a process that is gone; a live lock whose process is
//// gone. Every threshold is a guess, said where it is written.
////
//// The Updater, Live lock and Bots facts are read from a fresh section only: a
//// stale one says nothing here, and a failed read of one of them is for the
//// Developer page.

import genesis_prime/platform/health/tree
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import tools/dashboard/fact_view
import tools/dashboard/history.{type History, Rise}
import tools/dashboard/host_reading.{
  type Reading, type Section, ContainerRunning, Fresh, LiveLockGone, MachineDown,
  MachineUp, Never, NoNewReading, ReadFailed, Server, Stale, Unchanged,
  UpdateLockFree, UpdateLockGone, UpdateLockOwnerless, UpdateLockRun, Updater,
}

/// The one word the page opens with.
pub type Word {
  Up
  NeedsALook
  Down
}

/// The word and every problem behind it, the Down problems first.
pub type Verdict {
  Verdict(word: Word, problems: List(String))
}

/// The word as the page shows it.
pub fn word_text(word word: Word) -> String {
  case word {
    Up -> "Up"
    NeedsALook -> "Needs a look"
    Down -> "Down"
  }
}

/// The newest share of the schedulers' time that is busy, from which the
/// schedulers are called busy. A guess: an idle server measured 0.0001, and no
/// loaded run is on record here.
const busy_newest = 0.9

/// The mean busy share of the newest `busy_samples` samples, with `busy_newest`,
/// that calls the schedulers busy. A guess, as `busy_newest`.
const busy_mean = 0.8

/// How many of the newest samples the busy mean is taken over: 12, a minute of
/// the sampler's 5 s reports. A guess.
const busy_samples = 12

/// Judges a reading as of its own `composed_ms`.
pub fn judge(reading reading: Reading) -> Verdict {
  let down = down_problems(reading)
  let look =
    list.flatten([
      database_not_ready(reading),
      health_missing_or_still(reading),
      unreadable_facts(reading),
      read_ended_long_ago(reading),
      restarts_of(reading),
      log_rise_problems(reading),
      schedulers_busy(reading),
      update_problems(reading),
      live_lock_gone(reading),
    ])
  let word = case down, look {
    [], [] -> Up
    [], [_, ..] -> NeedsALook
    [_, ..], _ -> Down
  }
  Verdict(word:, problems: list.append(down, look))
}

/// The value of a fact that has one, fresh or stale.
fn known(section: Section(a)) -> Option(a) {
  case section {
    Fresh(value:, ..) | Stale(value:, ..) -> Some(value)
    Never(..) -> None
  }
}

/// Whether the machine's last read says it does not answer. The container lines
/// of such a report are left out, so the server, the connections and the database
/// are unknown while it holds, whatever they were before.
fn machine_down(reading: Reading) -> Bool {
  case known(reading.machine) {
    Some(MachineDown) -> True
    Some(MachineUp) | None -> False
  }
}

fn server_runs(reading: Reading) -> Bool {
  use <- bool.guard(when: machine_down(reading), return: False)
  case known(reading.server) {
    Some(Server(state: ContainerRunning, ..)) -> True
    Some(Server(..)) | None -> False
  }
}

// DOWN ------------------------------------------------------------------------

fn down_problems(reading: Reading) -> List(String) {
  case machine_down(reading) {
    True -> ["The Podman machine does not answer."]
    False ->
      list.append(server_not_running(reading), database_not_running(reading))
  }
}

fn server_not_running(reading: Reading) -> List(String) {
  case known(reading.server) {
    Some(Server(state:, ..)) ->
      case state {
        ContainerRunning -> []
        host_reading.ContainerStopping
        | host_reading.ContainerCreated
        | host_reading.ContainerExited
        | host_reading.ContainerMissing -> [
          "The play server is "
          <> fact_view.container(state).words
          <> "."
          <> held_on_purpose(reading),
        ]
      }
    None -> []
  }
}

/// A sentence for a server the updater holds down, and nothing otherwise.
fn held_on_purpose(reading: Reading) -> String {
  case reading.updater {
    Fresh(value: Updater(held: True, ..), ..) ->
      " The updater holds the service on purpose."
    Fresh(..) | Stale(..) | Never(..) -> ""
  }
}

fn database_not_running(reading: Reading) -> List(String) {
  case known(reading.database) {
    Some(database) ->
      case database.state {
        ContainerRunning -> []
        host_reading.ContainerStopping
        | host_reading.ContainerCreated
        | host_reading.ContainerExited
        | host_reading.ContainerMissing -> [
          "The play database is "
          <> fact_view.container(database.state).words
          <> ".",
        ]
      }
    None -> []
  }
}

// NEEDS A LOOK ----------------------------------------------------------------

fn database_not_ready(reading: Reading) -> List(String) {
  use <- bool.guard(when: machine_down(reading), return: [])
  case known(reading.database) {
    Some(host_reading.Database(state: ContainerRunning, ready: False)) -> [
      "The play database runs but does not accept a connection.",
    ]
    Some(host_reading.Database(..)) | None -> []
  }
}

/// No health report, or one that has stopped changing, while the server runs:
/// the sampler writes every 5 s, so a report that stays the same is the sign of
/// a hung server.
fn health_missing_or_still(reading: Reading) -> List(String) {
  use <- bool.guard(when: !server_runs(reading), return: [])
  case reading.health {
    Never(reason:) -> ["No health report: " <> reason <> "."]
    Stale(cause: Unchanged, read_ms:, ..) -> [
      "The health report has not changed for "
      <> fact_view.duration_words(reading.composed_ms - read_ms)
      <> ".",
    ]
    Fresh(..)
    | Stale(cause: ReadFailed(..), ..)
    | Stale(cause: NoNewReading, ..) -> []
  }
}

/// One sentence for each of the five facts that could not be read: its last
/// read failed, or it has never been read. A health report never read is the
/// sentence of `health_missing_or_still`, not this one. While the machine does
/// not answer the three container facts are not read on purpose, so they get no
/// sentence: the Down sentence says why.
fn unreadable_facts(reading: Reading) -> List(String) {
  let container_facts = case machine_down(reading) {
    True -> []
    False ->
      list.flatten([
        unreadable("The play server", reading.server, never_counts: True),
        unreadable(
          "The game connections",
          reading.connections,
          never_counts: True,
        ),
        unreadable("The play database", reading.database, never_counts: True),
      ])
  }
  list.flatten([
    unreadable("The Podman machine", reading.machine, never_counts: True),
    container_facts,
    unreadable("The health report", reading.health, never_counts: False),
  ])
}

fn unreadable(
  name: String,
  section: Section(a),
  never_counts never_counts: Bool,
) -> List(String) {
  case section {
    Stale(cause: ReadFailed(reason:), ..) -> [
      name <> " could not be read: " <> reason <> ".",
    ]
    Never(reason:) if never_counts -> [
      name <> " could not be read: " <> reason <> ".",
    ]
    Never(..)
    | Fresh(..)
    | Stale(cause: NoNewReading, ..)
    | Stale(cause: Unchanged, ..) -> []
  }
}

/// One sentence when any of the five facts is stale for want of a new read: the
/// age of the oldest read among them.
fn read_ended_long_ago(reading: Reading) -> List(String) {
  let ages =
    list.flatten([
      waiting_age(reading.machine, reading.composed_ms),
      waiting_age(reading.server, reading.composed_ms),
      waiting_age(reading.connections, reading.composed_ms),
      waiting_age(reading.database, reading.composed_ms),
      waiting_age(reading.health, reading.composed_ms),
    ])
  case list.max(ages, int.compare) {
    Ok(age) -> [
      "The last read ended " <> fact_view.duration_words(age) <> " ago.",
    ]
    Error(Nil) -> []
  }
}

fn waiting_age(section: Section(a), now_ms: Int) -> List(Int) {
  case section {
    Stale(cause: NoNewReading, read_ms:, ..) -> [now_ms - read_ms]
    Fresh(..)
    | Never(..)
    | Stale(cause: ReadFailed(..), ..)
    | Stale(cause: Unchanged, ..) -> []
  }
}

/// The sentence of each supervisor that restarted since the sampler began, as
/// the verdict lists it: the problems the Overview flashes.
pub fn supervisors_restarted(reading _reading: Reading) -> List(String) {
  panic as "the public list of restart sentences is not built"
}

/// A sentence for each supervisor that restarted since the sampler began, in the
/// order the Developer page lists them.
fn restarts_of(reading: Reading) -> List(String) {
  let listed = case known(reading.health) {
    Some(health) -> option.unwrap(health.report.tree, dict.new())
    None -> dict.new()
  }
  list.filter_map(tree.all(), fn(key) {
    case dict.get(listed, key) {
      Ok(Some(counted)) if counted.restarts > 0 ->
        Ok(
          fact_view.supervisor_name(key)
          <> " restarted "
          <> plural(counted.restarts, "time", "times")
          <> " since the sampler began.",
        )
      Ok(Some(_)) | Ok(None) | Error(Nil) -> Error(Nil)
    }
  })
}

/// The error and then the warning log lines that rose in the window. A guess: a
/// rise of 1 or more, as the counts of an idle server measured 0 for hours.
fn log_rise_problems(reading: Reading) -> List(String) {
  case history.log_rise(history: reading.history, now_ms: reading.composed_ms) {
    Some(Rise(warning:, error:, critical_or_worse:, span_ms:)) -> {
      let span = fact_view.duration_words(span_ms)
      let errors = error + critical_or_worse
      list.flatten([
        case errors >= 1 {
          True -> [
            plural(
              errors,
              "error or worse log line",
              "error or worse log lines",
            )
            <> " in the last "
            <> span
            <> ".",
          ]
          False -> []
        },
        case warning >= 1 {
          True -> [
            plural(warning, "warning log line", "warning log lines")
            <> " in the last "
            <> span
            <> ".",
          ]
          False -> []
        },
      ])
    }
    None -> []
  }
}

/// A sentence when the newest sample and the mean of the newest few are both
/// busy. It is judged only while the health report is fresh, since the samples
/// are that report's.
fn schedulers_busy(reading: Reading) -> List(String) {
  case reading.health {
    Fresh(..) ->
      case busy_share(reading.history) {
        Some(share) -> [
          "The schedulers are "
          <> int.to_string(float.round(share *. 100.0))
          <> " % busy.",
        ]
        None -> []
      }
    Stale(..) | Never(..) -> []
  }
}

/// The newest busy share, when it and the mean of the newest `busy_samples`
/// both reach their thresholds.
fn busy_share(history: History) -> Option(Float) {
  let recent = history.latest(history:, count: busy_samples)
  let shares =
    list.filter_map(recent, fn(sample) {
      option.to_result(sample.busy_share, Nil)
    })
  case recent, shares {
    [newest, ..], [_, ..] -> {
      let mean = float.sum(shares) /. int.to_float(list.length(shares))
      case newest.busy_share {
        Some(share) if share >=. busy_newest && mean >=. busy_mean -> Some(share)
        Some(_) | None -> None
      }
    }
    [], _ | _, [] -> None
  }
}

fn update_problems(reading: Reading) -> List(String) {
  case reading.updater {
    Fresh(value: Updater(lock:, ..), ..) ->
      case lock {
        UpdateLockRun(pid:) -> [
          "An update is running (process " <> int.to_string(pid) <> ").",
        ]
        UpdateLockGone(..) -> [
          "The updater's lock names a process that is gone.",
        ]
        UpdateLockFree | UpdateLockOwnerless -> []
      }
    Stale(..) | Never(..) -> []
  }
}

fn live_lock_gone(reading: Reading) -> List(String) {
  case reading.live_lock {
    Fresh(value: LiveLockGone(..), ..) -> [
      "The live lock names a process that is gone.",
    ]
    Fresh(..) | Stale(..) | Never(..) -> []
  }
}

/// A count and its noun: "1 time", "3 times".
fn plural(count: Int, one: String, many: String) -> String {
  int.to_string(count)
  <> " "
  <> case count {
    1 -> one
    _ -> many
  }
}
