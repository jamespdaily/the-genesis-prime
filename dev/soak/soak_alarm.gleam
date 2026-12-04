//// The alarm rule of a soak run (`scripts/workflow/soak/run.sh`): the logs of one run in,
//// the alarms out. A pure rule over three lists of lines; `main` is the tool the launcher runs
//// each minute against a run's folder.
////
//// ```
//// server.log (the VM's output, the `mem` lines) ─┐
//// events.log (the launcher's own lines) ─────────┼─▶ alarms ─▶ one line each on standard output
//// rss.log (the launcher's `rss` lines) ──────────┘
//// ```
////
//// What is an alarm:
//// - a line that starts an error report (`=ERROR REPORT====`), a crash report
////   (`=CRASH REPORT====`) or a supervisor's report (`=SUPERVISOR REPORT====`, which OTP 29's
////   default handler prints when a child ended); the line below it is the message, and
////   goes into the alarm's text. Info and warning reports are not alarms;
//// - a line `unhandled <server> message 0x<ID>` (`client_connection.unhandled_line`);
//// - the VM's line `Crash dump is being written`;
//// - an events line `server ended (status N)` when no `stop asked` line is in the events
////   (the launcher stopped it);
//// - an events line `bot N ended early`;
//// - memory growth: judged on the quiet samples only, one alarm per measure at most, for
////   `erlang:memory` (the `total=` MiB of the server's `mem` lines) and for the VM's
////   resident set (`rss` lines, MiB).
////
//// A sample is quiet when no bot is in and at least 70 s have passed since the last bot left:
//// a map stops its creatures 60 to 70 s after the last player left (`idle_stop_ms` 60000 and
//// `sweep_ms` 10000 of the Maps), so a sample taken sooner still counts a working map.
//// The memory limits are guesses until a night of data exists: the first quiet sample is the
//// baseline, and a quiet sample more than 15 percent over it, or three quiet samples each
//// higher than the one before, is an alarm (a 5-minute trial measured one quiet sample 14 MiB
//// above the ready line, the only measure there is).
////
//// Gap: a VM that is alive but silent (hung, or a sleeping Mac) raises no alarm; a gap in the
//// samples is not read. The unhandled-frame and report marks are read from the server's
//// output only; a password in plain text there is the filter's gap (`soak_log_filter`).

import argv
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string
import simplifile
import tools/dev_exit

/// What an alarm is about.
pub type Kind {
  ErrorReport
  CrashReport
  UnhandledFrame
  ServerEnded
  BotEndedEarly
  VmCrashDump
  MemoryGrowth
}

/// One alarm: its kind and the words that say what was found.
pub type Alarm {
  Alarm(kind: Kind, text: String)
}

/// The lines of a run's three logs: the server's output, the launcher's events and the
/// resident-memory samples.
pub type Logs {
  Logs(server: List(String), events: List(String), rss: List(String))
}

/// The seconds after the last bot left before a sample is quiet.
const quiet_after_seconds = 70

/// The percent over the baseline a quiet sample may be.
const growth_limit_percent = 15

/// The number of rises in a row among quiet samples that is growth.
const rises_in_a_row = 3

/// The alarms the logs hold.
pub fn alarms(logs logs: Logs) -> List(Alarm) {
  let stopped = list.any(logs.events, string.contains(_, "stop asked"))
  let events = list.filter_map(logs.events, event_alarm(_, stopped:))
  let visits = visits(logs.events)
  list.flatten([
    server_alarms(logs.server),
    events,
    memory_alarm(
      "erlang:memory",
      list.filter_map(logs.server, sample(_, "mem", "total=")),
      visits,
    ),
    memory_alarm(
      "rss",
      list.filter_map(logs.rss, sample(_, "rss", "mib=")),
      visits,
    ),
  ])
}

/// The words a kind is printed with.
pub fn kind_name(kind: Kind) -> String {
  case kind {
    ErrorReport -> "error-report"
    CrashReport -> "crash-report"
    UnhandledFrame -> "unhandled-frame"
    ServerEnded -> "server-ended"
    BotEndedEarly -> "bot-ended-early"
    VmCrashDump -> "vm-crash-dump"
    MemoryGrowth -> "memory-growth"
  }
}

// ── The server's output ─────────────────────────────────────────────────────

fn server_alarms(lines: List(String)) -> List(Alarm) {
  case lines {
    [] -> []
    [line, ..rest] -> {
      let next = case rest {
        [below, ..] -> string.trim(below)
        [] -> ""
      }
      let here = case report_kind(line) {
        Ok(kind) -> [Alarm(kind:, text: report_text(line, next))]
        Error(Nil) -> other_server_alarm(line)
      }
      list.append(here, server_alarms(rest))
    }
  }
}

fn report_kind(line: String) -> Result(Kind, Nil) {
  case
    string.starts_with(line, "=ERROR REPORT===="),
    string.starts_with(line, "=SUPERVISOR REPORT===="),
    string.starts_with(line, "=CRASH REPORT====")
  {
    True, _, _ | _, True, _ -> Ok(ErrorReport)
    _, _, True -> Ok(CrashReport)
    _, _, _ -> Error(Nil)
  }
}

fn report_text(header: String, message: String) -> String {
  case message {
    "" -> header
    _ -> header <> ": " <> message
  }
}

fn other_server_alarm(line: String) -> List(Alarm) {
  case
    string.contains(line, "unhandled "),
    string.contains(line, " message 0x")
  {
    True, True -> [Alarm(kind: UnhandledFrame, text: string.trim(line))]
    _, _ ->
      case string.contains(line, "Crash dump is being written") {
        True -> [Alarm(kind: VmCrashDump, text: string.trim(line))]
        False -> []
      }
  }
}

// ── The launcher's events ───────────────────────────────────────────────────

fn event_alarm(line: String, stopped stopped: Bool) -> Result(Alarm, Nil) {
  let words = string.trim(strip_time(line))
  case string.starts_with(words, "server ended"), stopped {
    True, False -> Ok(Alarm(kind: ServerEnded, text: words))
    _, _ ->
      case
        string.starts_with(words, "bot ")
        && string.ends_with(words, " ended early")
      {
        True -> Ok(Alarm(kind: BotEndedEarly, text: words))
        False -> Error(Nil)
      }
  }
}

/// The line without its leading `t=<seconds> `.
fn strip_time(line: String) -> String {
  case string.starts_with(line, "t="), string.split_once(line, " ") {
    True, Ok(#(_, rest)) -> rest
    _, _ -> line
  }
}

fn time_of(line: String) -> Result(Int, Nil) {
  case string.split_once(line, " ") {
    Ok(#(stamp, _)) -> stamp |> string.drop_start(2) |> int.parse
    Error(Nil) -> Error(Nil)
  }
}

// ── Memory ──────────────────────────────────────────────────────────────────

/// A bot's visit: the second it came and, when it left, the second it did.
type Visit {
  Came(at: Int)
  Left(at: Int)
}

fn visits(events: List(String)) -> List(Visit) {
  list.filter_map(events, fn(line) {
    use at <- result.try(time_of(line))
    let words = strip_time(line)
    case
      string.starts_with(words, "bot "),
      string.contains(words, " started"),
      string.contains(words, " ended")
    {
      True, True, _ -> Ok(Came(at:))
      True, _, True -> Ok(Left(at:))
      _, _, _ -> Error(Nil)
    }
  })
}

/// Whether the sample at this second is quiet: no bot is in, and the last to leave left
/// at least `quiet_after_seconds` ago.
fn is_quiet(at: Int, visits: List(Visit)) -> Bool {
  let seen = list.filter(visits, fn(visit) { visit.at <= at })
  let came =
    list.count(seen, fn(visit) {
      case visit {
        Came(..) -> True
        Left(..) -> False
      }
    })
  let left =
    list.filter_map(seen, fn(visit) {
      case visit {
        Left(at: when) -> Ok(when)
        Came(..) -> Error(Nil)
      }
    })
  case list.reduce(left, int.max) {
    Ok(last) ->
      came - list.length(left) <= 0 && at - last >= quiet_after_seconds
    Error(Nil) -> False
  }
}

/// A sample line of this kind (`mem` or `rss`) as #(seconds, MiB): its `t=` word and the word
/// that starts with `field`.
fn sample(
  line: String,
  kind: String,
  field: String,
) -> Result(#(Int, Int), Nil) {
  case string.split(line, " ") {
    [first, ..words] if first == kind -> {
      use at <- result.try(number_after(words, "t="))
      use mib <- result.try(number_after(words, field))
      Ok(#(at, mib))
    }
    _ -> Error(Nil)
  }
}

fn number_after(words: List(String), prefix: String) -> Result(Int, Nil) {
  list.find(words, string.starts_with(_, prefix))
  |> result.try(fn(word) {
    int.parse(string.drop_start(word, string.length(prefix)))
  })
}

fn memory_alarm(
  measure: String,
  samples: List(#(Int, Int)),
  visits: List(Visit),
) -> List(Alarm) {
  let quiet =
    samples
    |> list.filter(fn(sample) { is_quiet(sample.0, visits) })
    |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  case quiet {
    [] -> []
    [#(_, baseline), ..rest] -> {
      case
        first_growth(
          measure:,
          baseline:,
          previous: baseline,
          rises: 0,
          quiet: rest,
        )
      {
        Ok(alarm) -> [alarm]
        Error(Nil) -> []
      }
    }
  }
}

fn first_growth(
  measure measure: String,
  baseline baseline: Int,
  previous previous: Int,
  rises rises: Int,
  quiet quiet: List(#(Int, Int)),
) -> Result(Alarm, Nil) {
  case quiet {
    [] -> Error(Nil)
    [#(at, mib), ..rest] -> {
      let rises = case mib > previous {
        True -> rises + 1
        False -> 0
      }
      case
        mib * 100 > baseline * { 100 + growth_limit_percent },
        rises >= rises_in_a_row
      {
        True, _ ->
          Ok(Alarm(
            kind: MemoryGrowth,
            text: measure
              <> " grew: "
              <> int.to_string(mib)
              <> " MiB at t="
              <> int.to_string(at)
              <> ", over "
              <> int.to_string(growth_limit_percent)
              <> " percent above the first quiet sample, "
              <> int.to_string(baseline)
              <> " MiB",
          ))
        _, True ->
          Ok(Alarm(
            kind: MemoryGrowth,
            text: measure
              <> " grew: "
              <> int.to_string(rises_in_a_row)
              <> " quiet samples in a row each higher than the one before, "
              <> int.to_string(mib)
              <> " MiB at t="
              <> int.to_string(at),
          ))
        False, False ->
          first_growth(measure:, baseline:, previous: mib, rises:, quiet: rest)
      }
    }
  }
}

// ── The tool ────────────────────────────────────────────────────────────────

/// `gleam run -m soak/soak_alarm -- RUN_FOLDER`: prints one line `KIND: TEXT` for each alarm
/// in the folder's `server.log`, `events.log` and `rss.log` (a missing file is no lines).
pub fn main() -> Nil {
  case argv.load().arguments {
    [folder] -> {
      let read = fn(name) {
        simplifile.read(folder <> "/" <> name)
        |> result.unwrap("")
        |> string.split("\n")
      }
      let found =
        alarms(Logs(
          server: read("server.log"),
          events: read("events.log"),
          rss: read("rss.log"),
        ))
      list.each(found, fn(alarm) {
        io.println(kind_name(alarm.kind) <> ": " <> one_line(alarm.text))
      })
    }
    _ -> {
      io.println_error("usage: gleam run -m soak/soak_alarm -- RUN_FOLDER")
      dev_exit.halt(2)
    }
  }
}

fn one_line(text: String) -> String {
  text |> string.replace("\n", " ") |> string.replace("\r", " ")
}
